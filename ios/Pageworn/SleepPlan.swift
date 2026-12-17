import Foundation

struct SleepPlan: Codable, Equatable {
    var enabled = false
    var length = 30  // Zero follows the current segment.
    var presets = [15, 30, 45, 60]
    var automatic = false
    var start = 22 * 60
    var end = 7 * 60
    var applied: Date?

    mutating func remove(_ minutes: Int) {
        guard presets.count > 1 else { return }
        presets.removeAll { $0 == minutes }
        if length == minutes {
            length = presets.min { abs($0 - minutes) < abs($1 - minutes) } ?? length
        }
    }

    // Only act on a new edge. A manual choice inside a window must survive relaunch.
    mutating func update(now: Date, calendar: Calendar = .current) -> Bool {
        guard automatic, start != end else { applied = nil; return false }
        func time(_ minute: Int, day: Int) -> Date? {
            guard let date = calendar.date(byAdding: .day, value: day, to: now) else { return nil }
            var components = calendar.dateComponents([.year, .month, .day], from: date)
            components.hour = minute / 60
            components.minute = minute % 60
            return calendar.date(from: components)
        }
        var edges: [(date: Date, on: Bool)] = []
        for day in -2...0 {
            if let from = time(start, day: day), let until = time(end, day: start < end ? day : day + 1), from < until {
                edges.append((from, true))
            }
            if let until = time(end, day: day) { edges.append((until, false)) }
        }
        guard let latest = edges.filter({ $0.date <= now }).max(by: { $0.date < $1.date }),
            latest.date != applied
        else { return false }
        let reset = applied == nil
        applied = latest.date
        if latest.on || !reset { enabled = latest.on }
        return latest.on
    }
}
