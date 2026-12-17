import SwiftUI

struct Connect: View {
    @Environment(Reader.self) var reader
    @Environment(\.dismiss) var dismiss
    var existing: Address?
    @State private var address = ""
    @State private var label = ""
    @State private var allowHTTP = false
    @State private var name = ""
    @State private var password = ""
    @State private var verified: Address?
    @State private var fingerprint: String?
    @State private var error: String?
    @State private var pending: LoginCandidate?
    @State private var busy = false
    @State private var operation: Task<Void, Never>?
    @FocusState private var focus: Field?
    private enum Field { case address, user, password }

    private var incomplete: Bool {
        address.trimmed.isEmpty || (address.trimmed.lowercased().hasPrefix("http://") && !allowHTTP)
            || (verified != nil && (name.trimmed.isEmpty || password.isEmpty))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Connect to server").font(.book(28, "Bold")).accessibilityAddTraits(.isHeader)
                Divider()
                field("Audiobookshelf address") {
                    TextField("https://books.example.com", text: $address)
                        .textContentType(.URL).keyboardType(.URL).focused($focus, equals: .address)
                        .disabled(existing != nil).submitLabel(.continue)
                }
                .onChange(of: address) { reset() }
                if address.trimmed.lowercased().hasPrefix("http://") {
                    Text(
                        "Pageworn will send your password and books to this address without encryption. Anyone on the same network can read them."
                    )
                    Toggle("Allow unencrypted access", isOn: $allowHTTP).onChange(of: allowHTTP) { reset() }
                }
                field("Label (optional)") { TextField("Home", text: $label) }
                if verified != nil {
                    field("User name") {
                        TextField("User name", text: $name).textContentType(.username).focused($focus, equals: .user)
                            .submitLabel(.next)
                    }
                    field("Password") {
                        SecureField("Password", text: $password).textContentType(.password).focused(
                            $focus, equals: .password
                        ).submitLabel(.go)
                    }
                }
                if let error {
                    Text(error).foregroundStyle(Color.oxblood)
                    if error.contains("Local Network") { NetworkSettingsLink() }
                }
                if let fingerprint {
                    Text(
                        existing == nil
                            ? "Your phone doesn’t recognize this certificate."
                            : "This address’s certificate has changed.")
                    Text("Compare this SHA-256 fingerprint with the certificate on your server.")
                    Text(fingerprint).font(.footnote.monospaced()).textSelection(.enabled)
                    Button("Trust this certificate") { submit(trust: fingerprint) }
                } else {
                    Button {
                        submit()
                    } label: {
                        HStack {
                            if busy { ProgressView().tint(Color.paper) }
                            Text(verified == nil ? "Continue" : "Sign in").font(.book(18, "SemiBold"))
                        }.frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(incomplete || busy ? Color.ink : Color.paper)
                    .disabled(incomplete)
                }
            }.padding(22).disabled(busy).textInputAutocapitalization(.never).autocorrectionDisabled()
        }
        .scrollDismissesKeyboard(.interactively)
        .onSubmit {
            if focus == .user { focus = .password } else { submit() }
        }
        .onAppear {
            if let existing, address.isEmpty {
                address = existing.base.absoluteString
                allowHTTP = existing.base.scheme == "http"
                label = existing.label
            }
            if name.isEmpty { name = reader.shelf.username }
        }
        .onDisappear { operation?.cancel() }
        .alert(item: $pending) { login in
            let library = login.libraries.first { $0.id == reader.shelf.evidence }
            return Alert(
                title: Text("Add address?"),
                message: Text(
                    "Signed in as \(login.user.username)."
                        + (library.map { " This address reaches your library \($0.name)." } ?? "")),
                primaryButton: .default(Text("Add address")) { finish(login) },
                secondaryButton: .cancel { reader.revoke(login.address, login.user.refreshToken) })
        }
        .page()
    }

    private func field<Content: View>(_ title: String, @ViewBuilder input: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.book(17, "SemiBold"))
            input().accessibilityLabel(title).outlineField()
        }
    }

    private func reset() { verified = nil; fingerprint = nil; error = nil }

    private func finish(_ login: LoginCandidate) {
        do {
            let first = reader.shelf.account == nil
            try reader.accept(login)
            password = ""
            if !first { dismiss() }
        } catch {
            reader.revoke(login.address, login.user.refreshToken)
            self.error = error.localizedDescription
        }
    }

    private func submit(trust: String? = nil) {
        guard !busy, !incomplete else { return }
        busy = true
        fingerprint = nil
        error = nil
        focus = nil
        operation = Task {
            defer { busy = false }
            do {
                guard var target = verified else {
                    var candidate = try Address(address, label: label, allowHTTP: allowHTTP)
                    if let known = reader.shelf.addresses.first(where: { $0.base == candidate.base }) {
                        candidate = known
                    }
                    if let trust { candidate.pin = trust }
                    try await Server.check(candidate)
                    try Task.checkCancellation()
                    verified = candidate
                    focus = .user
                    return
                }
                if !label.trimmed.isEmpty { target.label = label.trimmed }
                target.enabled = true
                let login = try await reader.login(target, name: name, password: password)
                if reader.shelf.account != nil && !reader.shelf.addresses.contains(where: { $0.id == target.id }) {
                    pending = login
                } else {
                    finish(login)
                }
            } catch Problem.certificate(let hash) { verified = nil; fingerprint = hash } catch is CancellationError {
                return
            } catch { self.error = error.localizedDescription }
        }
    }
}

struct NetworkSettingsLink: View {
    var body: some View {
        Link("Open iPhone Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
    }
}

struct Addresses: View {
    @Environment(Reader.self) var reader
    @State private var results = [UUID: String]()
    @State private var removal: Address?
    @State private var renaming: Address?
    @State private var newLabel = ""
    var body: some View {
        @Bindable var reader = reader
        Form {
            Section("Connection") {
                Picker("Use", selection: $reader.shelf.pinned) {
                    Text("Automatic").tag(UUID?.none)
                    ForEach(reader.shelf.addresses.filter(\.enabled)) { Text($0.label).tag(Optional($0.id)) }
                }.onChange(of: reader.shelf.pinned) { reader.routesChanged() }
                NavigationLink("Add address") { Connect() }
            }
            ForEach(reader.shelf.addresses) { address in
                Section {
                    Toggle(
                        address.label,
                        isOn: Binding(
                            get: { address.enabled },
                            set: { value in
                                change(address) { $0.enabled = value }
                                if !value && reader.shelf.pinned == address.id { reader.shelf.pinned = nil }
                                reader.routesChanged()
                            }))
                    Text(address.base.absoluteString).textSelection(.enabled)
                    if reader.shelf.last == address.id { Label("Last connected", systemImage: "checkmark") }
                    Button("Edit label") {
                        newLabel = address.label; renaming = address
                    }
                    NavigationLink(address.signedIn ? "Sign in again" : "Sign in") { Connect(existing: address) }
                    Button("Test connection") {
                        results[address.id] = "Connecting…"
                        Task {
                            do {
                                try await Server.check(address); results[address.id] = "Server reachable"
                            } catch Problem.certificate(let hash) {
                                results[address.id] = "Certificate changed. Sign in again to verify it.\n\(hash)"
                            } catch { results[address.id] = error.localizedDescription }
                        }
                    }
                    if let result = results[address.id] {
                        Text(result).font(.footnote)
                        if result.contains("Local Network") { NetworkSettingsLink() }
                    }
                    if reader.shelf.addresses.first != address { Button("Move up") { move(address, -1) } }
                    if reader.shelf.addresses.last != address { Button("Move down") { move(address, 1) } }
                    Button("Remove address", role: .destructive) { removal = address }
                }.listRowBackground(Color.raised)
            }
        }.navigationTitle("Server addresses").page()
            .alert(
                "Edit label", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
                presenting: renaming
            ) { address in
                TextField("Label", text: $newLabel)
                Button("Cancel", role: .cancel) {}
                Button("Save") { reader.rename(address, label: newLabel) }
            }
            .alert(item: $removal) { address in
                Alert(
                    title: Text("Remove \(address.label)?"),
                    message: Text("Your downloads and saved places will stay on this phone."),
                    primaryButton: .destructive(Text("Remove")) { reader.signOut(remove: address.id) },
                    secondaryButton: .cancel())
            }
    }
    private func change(_ address: Address, _ edit: (inout Address) -> Void) {
        if let i = reader.shelf.addresses.firstIndex(where: { $0.id == address.id }) {
            edit(&reader.shelf.addresses[i])
        }
    }
    private func move(_ address: Address, _ offset: Int) {
        guard let i = reader.shelf.addresses.firstIndex(of: address),
            reader.shelf.addresses.indices.contains(i + offset)
        else { return }
        reader.shelf.addresses.swapAt(i, i + offset)
        reader.routesChanged()
    }
}

struct SettingsView: View {
    @Environment(Reader.self) var reader
    @State private var confirm = false
    var body: some View {
        @Bindable var reader = reader
        Form {
            Section("Interface") {
                if reader.widgetFailure {
                    Button("Couldn’t update your widgets. Retry") { reader.publishWidgets() }
                }
                Toggle("Sound effects", isOn: $reader.shelf.sound).onChange(of: reader.shelf.sound) {
                    reader.save(); reader.sound()
                }
            }.listRowBackground(Color.raised)
            Section("Server") {
                NavigationLink("Server addresses") { Addresses() }
            }.listRowBackground(Color.raised)
            Section("Skip keys") {
                skip("Skip back", $reader.shelf.back)
                skip("Skip forward", $reader.shelf.forward)
            }.listRowBackground(Color.raised)
            Section("Sleep") {
                NavigationLink("Sleep timer") { SleepEditor(plan: $reader.shelf.sleep) }
            }.listRowBackground(Color.raised)
            Section("Account") {
                if reader.signedIn {
                    Text(reader.shelf.username)
                    Button("Sign out", role: .destructive) { confirm = true }
                } else {
                    NavigationLink("Sign in") { Connect(existing: reader.shelf.addresses.first) }
                }
            }.listRowBackground(Color.raised)
            Section("About") {
                ShareLink(item: (["Pageworn connection log"] + reader.diagnostics).joined(separator: "\n")) {
                    Label("Export diagnostics", systemImage: "square.and.arrow.up")
                }
                NavigationLink("Open-source licences") { Notices() }
                LabeledContent(
                    "Version",
                    value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            }.listRowBackground(Color.raised)
        }
        .navigationTitle("Settings").page()
        .confirmationDialog(
            "Sign out? Your downloaded books and saved places stay on this phone.", isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button("Sign out", role: .destructive) { reader.signOut() }
        }
    }
    private func skip(_ label: String, _ value: Binding<Int>) -> some View {
        Picker(label, selection: value) {
            ForEach([5, 10, 15, 30, 45, 60], id: \.self) { Text("\($0) seconds") }
        }.onChange(of: value.wrappedValue) {
            reader.save(); reader.player.intervals(); reader.publishWidgets()
        }
    }
}

struct SleepEditor: View {
    @Binding var plan: SleepPlan
    @Environment(Reader.self) var reader
    @State private var minutes = ""
    @State private var equal = false
    var body: some View {
        Form {
            Section("Presets") {
                ForEach(plan.presets, id: \.self) { length in
                    HStack {
                        Text("\(length) min")
                        Spacer()
                        Button {
                            plan.remove(length)
                        } label: {
                            Image(systemName: "minus.circle").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Remove \(length) minutes").disabled(plan.presets.count == 1)
                    }
                }
                if plan.presets.count < 8 {
                    HStack {
                        TextField("1 to 720 minutes", text: $minutes).keyboardType(.numberPad)
                        Button("Add") {
                            guard let n = Int(minutes) else { return }
                            plan.presets.append(n)
                            plan.presets.sort()
                            minutes = ""
                        }.disabled(!(1...720).contains(Int(minutes) ?? 0) || plan.presets.contains(Int(minutes) ?? 0))
                    }
                }
            }.listRowBackground(Color.raised)
            Section("Automatic sleep") {
                Toggle("Turn on daily", isOn: $plan.automatic).onChange(of: plan.automatic) { plan.applied = nil }
                if plan.automatic {
                    DatePicker("Start", selection: time(true), displayedComponents: .hourAndMinute)
                    DatePicker("End", selection: time(false), displayedComponents: .hourAndMinute)
                    if equal { Text("Choose different start and end times.").foregroundStyle(Color.oxblood) }
                }
            }.listRowBackground(Color.raised)
        }.navigationTitle("Sleep timer").page().onChange(of: plan) {
            reader.player.checkWindow(); reader.save()
        }
    }

    private func time(_ start: Bool) -> Binding<Date> {
        Binding {
            let n = start ? plan.start : plan.end
            return Calendar.current.date(bySettingHour: n / 60, minute: n % 60, second: 0, of: Date()) ?? Date()
        } set: { date in
            let n = Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date)
            equal = n == (start ? plan.end : plan.start)
            guard !equal else { return }
            if start { plan.start = n } else { plan.end = n }
            plan.applied = nil
        }
    }
}

struct Notices: View {
    let entries = [
        "Pageworn": "LICENSE", "Spectral": "spectral_ofl.txt", "Interface Sounds": "pw_sound_credits.txt",
        "Ogg": "ogg.txt", "Vorbis": "vorbis.txt", "Opus": "opus.txt", "Opusfile": "opusfile.txt",
        "Opusenc": "libopusenc.txt",
    ]
    var body: some View {
        List(entries.keys.sorted(), id: \.self) { name in
            NavigationLink(name) {
                ScrollView {
                    if let file = entries[name], let url = Bundle.main.url(forResource: file, withExtension: nil),
                        let text = try? String(contentsOf: url, encoding: .utf8)
                    {
                        Text(text).textSelection(.enabled).padding()
                    } else {
                        Text("Couldn’t open the licence.")
                    }
                }.navigationTitle(name).page()
            }.listRowBackground(Color.raised)
        }.navigationTitle("Open-source licences").page()
    }
}
