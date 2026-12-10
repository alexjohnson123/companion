import Foundation

/// How many treats the Pet has earned today. A treat is earned each time an
/// Agent Session finishes a task; the count starts over each day.
struct TreatTally: Equatable, Sendable {
    private(set) var count = 0
    /// The day the count belongs to, as `yyyy-MM-dd` in the local calendar.
    private(set) var day = ""

    /// Today's count: zero once the day has rolled over, even before the
    /// next treat resets it.
    func count(on date: Date = .now, calendar: Calendar = .current) -> Int {
        day == Self.stamp(date, calendar) ? count : 0
    }

    mutating func earn(on date: Date = .now, calendar: Calendar = .current) {
        let today = Self.stamp(date, calendar)
        if day != today {
            day = today
            count = 0
        }
        count += 1
    }

    private static func stamp(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // MARK: - Persistence

    private static let countKey = "treats.count"
    private static let dayKey = "treats.day"

    static func load(from defaults: UserDefaults = .standard) -> TreatTally {
        TreatTally(count: defaults.integer(forKey: countKey), day: defaults.string(forKey: dayKey) ?? "")
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(count, forKey: Self.countKey)
        defaults.set(day, forKey: Self.dayKey)
    }
}
