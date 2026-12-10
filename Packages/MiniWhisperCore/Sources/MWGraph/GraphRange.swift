import Foundation

/// The graph's range (R13) and the movers' two fixed windows (R15), in local days.
public enum GraphRange: String, Sendable, Codable, CaseIterable {
    case all
    case last12Months = "12m"
    case last90Days = "90d"

    /// A meeting is in the range when it started at or after this; nil for all time.
    public func start(now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        let start: Date? = switch self {
        case .all: nil
        case .last12Months: calendar.date(byAdding: .month, value: -12, to: today)
        case .last90Days: calendar.date(byAdding: .day, value: -89, to: today)
        }
        return start.map { calendar.startOfDay(for: $0) }
    }

    /// Today and the 29 local days before it.
    public static func recentWindow(now: Date, calendar: Calendar) -> Range<Date> {
        let today = calendar.startOfDay(for: now)
        return day(-29, from: today, calendar)..<day(1, from: today, calendar)
    }

    /// The 30 local days before the recent window.
    public static func earlierWindow(now: Date, calendar: Calendar) -> Range<Date> {
        let recent = recentWindow(now: now, calendar: calendar).lowerBound
        return day(-30, from: recent, calendar)..<recent
    }

    private static func day(_ offset: Int, from midnight: Date, _ calendar: Calendar) -> Date {
        // Adding days to a local midnight stays on a local midnight across a clock change.
        calendar.date(byAdding: .day, value: offset, to: midnight) ?? midnight
    }
}
