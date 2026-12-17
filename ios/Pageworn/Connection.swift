import CryptoKit
import Foundation
import Security

struct Address: Codable, Identifiable, Equatable {
    let id: UUID
    let base: URL
    var label: String
    var enabled = true
    var pin: String?
    var signedIn = false

    init(_ input: String, label: String, allowHTTP: Bool, id: UUID = UUID()) throws {
        let invalid = Problem.message("Enter a web address, such as https://books.example.com/audiobookshelf.")
        let raw = input.trimmed
        guard !raw.contains(where: { $0.isWhitespace || $0 == "\\" }),
            var parts = URLComponents(string: raw.contains("://") ? raw : "https://" + raw),
            let host = parts.host?.lowercased(), !host.isEmpty, let scheme = parts.scheme?.lowercased(),
            scheme == "https" || (scheme == "http" && allowHTTP),
            parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
            (1...65535).contains(parts.port ?? 1),
            !parts.path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." }),
            !parts.path.contains("%"), !parts.path.contains("\\")
        else { throw invalid }
        parts.host = host
        parts.scheme = scheme
        if parts.port == (scheme == "http" ? 80 : 443) { parts.port = nil }
        let path = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        parts.path = path.isEmpty ? "/" : "/\(path)/"
        guard let url = parts.url else { throw invalid }
        self.id = id
        self.label = label.trimmed.isEmpty ? host : label.trimmed
        base = url
    }

    func endpoint(_ path: [String], query: [String: String] = [:]) throws -> URL {
        var url = base
        for part in path {
            guard !part.isEmpty, part != ".", part != "..",
                !part.contains(where: { "/\\%?#".contains($0) || $0.isNewline })
            else { throw Problem.mismatch }
            url.appendPathComponent(part)
        }
        if !query.isEmpty { url.append(queryItems: query.map { URLQueryItem(name: $0.key, value: $0.value) }) }
        return url
    }

    func permits(_ url: URL) -> Bool {
        url.scheme == base.scheme && url.host == base.host && url.port == base.port && url.user == nil
            && url.password == nil && url.path(percentEncoded: false).hasPrefix(base.path(percentEncoded: false))
            && !url.path.contains("%") && !url.path.contains("\\")
            && !url.path.split(separator: "/").contains(where: { $0 == ".." || $0 == "." })
    }
}

struct Tokens: Codable {
    let access: String
    let refresh: String
    var nearExpiry: Bool {
        let pieces = access.split(separator: ".")
        guard pieces.count == 3 else { return false }
        var payload = pieces[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
        guard let data = Data(base64Encoded: payload),
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let exp = body["exp"] as? Double
        else { return false }
        return exp < Date().timeIntervalSince1970 + 45
    }
}

enum Vault {
    private static func key(_ address: Address) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword, kSecAttrService: "ch.lkmc.pageworn.session",
            kSecAttrAccount: address.id.uuidString + address.base.absoluteString.digest,
        ]
    }
    static func read(_ address: Address) throws -> Tokens {
        var query = key(address)
        query[kSecReturnData] = true
        var value: CFTypeRef?
        let result = SecItemCopyMatching(query as CFDictionary, &value)
        if result == errSecItemNotFound { throw Problem.session }
        guard result == errSecSuccess, let data = value as? Data else { throw Problem.credentials }
        return try JSONDecoder().decode(Tokens.self, from: data)
    }
    static func write(_ tokens: Tokens?, _ address: Address) throws {
        var query = key(address)
        guard let tokens else {
            let result = SecItemDelete(query as CFDictionary)
            guard result == errSecSuccess || result == errSecItemNotFound else { throw Problem.credentials }
            return
        }
        let data = try JSONEncoder().encode(tokens)
        let update = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        if update == errSecSuccess { return }
        query[kSecValueData] = data
        query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard update == errSecItemNotFound, SecItemAdd(query as CFDictionary, nil) == errSecSuccess else {
            throw Problem.credentials
        }
    }
}

// One request, one serial delegate queue and one destination. This also prevents a
// connection accepted under a leaf pin from being reused by a different address.
final class Exchange: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let address: Address
    let sink: FileSink?
    let limit: Int
    private var failure: Error?
    private var data = Data()
    private var continuation: CheckedContinuation<Data, Error>?
    private var response: HTTPURLResponse?

    init(_ address: Address, sink: FileSink? = nil, limit: Int = 64 << 20) {
        self.address = address
        self.sink = sink
        self.limit = limit
    }

    func send(_ request: URLRequest) async throws -> Data {
        guard let url = request.url, address.permits(url) else { throw Problem.mismatch }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = sink == nil ? 60 : 86400
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                continuation = c
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
            let trust = challenge.protectionSpace.serverTrust,
            let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first
        else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let hash = SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map { String(format: "%02X", $0) }.joined(
            separator: ":")
        if let expected = address.pin, hash == expected {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else if address.pin == nil, SecTrustEvaluateWithError(trust, nil) {
            completionHandler(.performDefaultHandling, nil)
        } else {
            failure = Problem.certificate(hash)
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let target = request.url, address.permits(target), request.httpMethod == "GET", sink == nil else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        do {
            guard let http = response as? HTTPURLResponse else { throw Problem.offline }
            self.response = http
            switch http.statusCode {
            case 401: throw Problem.session
            case 403: throw Problem.denied
            case 429: throw Problem.message("Too many sign-in attempts. Try again in a few minutes.")
            case 500...599: throw Problem.offline
            case 200...299: try sink?.begin(http)
            case 416:
                try sink?.begin(http)
                throw Problem.mismatch
            case 404: throw Problem.mismatch
            default: throw Problem.message("The server refused this request (HTTP \(http.statusCode)).")
            }
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        do {
            if let sink {
                try sink.write(chunk)
            } else if data.count + chunk.count <= limit {
                data.append(chunk)
            } else {
                throw Problem.mismatch
            }
        } catch {
            failure = error
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer { continuation = nil }
        do {
            if let failure { throw failure }
            if let error = error as? URLError {
                if error.code == .cancelled { throw CancellationError() }
                if error.networkUnavailableReason == .cellular {
                    throw Problem.message("Allow cellular data for Pageworn or use Wi-Fi.")
                }
                if (error as NSError).userInfo.values.contains(where: {
                    String(describing: $0).lowercased().contains("local network prohibited")
                }) {
                    throw Problem.localNetwork
                }
                throw Problem.offline
            }
            guard response != nil else { throw Problem.offline }
            try sink?.finish()
            continuation?.resume(returning: data)
        } catch { continuation?.resume(throwing: error) }
    }
}

struct Account: Decodable {
    let id, username: String
    let accessToken, refreshToken: String?
    struct Permissions: Decodable { let download: Bool }
    let permissions: Permissions
    func tokens() throws -> Tokens {
        guard let accessToken, !accessToken.isEmpty, let refreshToken, !refreshToken.isEmpty else {
            throw Problem.session
        }
        return Tokens(access: accessToken, refresh: refreshToken)
    }
}

enum Server {
    struct Login: Decodable { let user: Account }
    struct Libraries: Decodable {
        let libraries: [Library]
        var books: [Library] {
            libraries.filter { $0.mediaType == "book" }.sorted { $0.displayOrder < $1.displayOrder }
        }
    }
    struct Status: Decodable { let serverVersion: String; let authMethods: [String] }

    static func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            throw Problem.message("The server sent an unreadable response. Check the address and try again.")
        }
    }

    static func check(_ address: Address, timeout: Double = 12) async throws {
        let request = URLRequest(url: try address.endpoint(["status"]), timeoutInterval: timeout)
        let status: Status = try decode(await Exchange(address).send(request))
        guard status.serverVersion.range(of: "^[0-9]+[.][0-9]+[.][0-9]+", options: .regularExpression) != nil,
            status.serverVersion.compare("2.26.0", options: .numeric) != .orderedAscending
        else {
            throw Problem.message("This server needs Audiobookshelf 2.26 or later.")
        }
        guard status.authMethods.contains("local") else {
            throw Problem.message("This server doesn’t offer password sign-in.")
        }
    }

    static func post(_ address: Address, _ path: [String], password: [String: String]? = nil, refresh: String? = nil)
        async throws -> Data
    {
        var request = URLRequest(url: try address.endpoint(path), timeoutInterval: 12)
        request.httpMethod = "POST"
        if let password {
            request.setValue("true", forHTTPHeaderField: "x-return-tokens")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(password)
        }
        request.setValue(refresh, forHTTPHeaderField: "x-refresh-token")
        return try await Exchange(address).send(request)
    }

    static func get(
        _ address: Address, _ path: [String], query: [String: String] = [:], access: String?, sink: FileSink? = nil
    ) async throws -> Data {
        var request = URLRequest(
            url: try address.endpoint(["api"] + path, query: query), timeoutInterval: sink == nil ? 15 : 45)
        if let access { request.setValue("Bearer " + access, forHTTPHeaderField: "Authorization") }
        sink?.configure(&request)
        return try await Exchange(address, sink: sink, limit: access == nil ? 16 << 20 : 64 << 20).send(request)
    }
}
