import Foundation

/// Settings → General → Clock (your ask, 2026-11-23): Match macOS, 12-hour or 24-hour, for every time Brim shows.
public enum ClockFormat: String, CaseIterable, Sendable {
    case system
    case twelveHour = "12"
    case twentyFourHour = "24"

    public var title: String {
        switch self {
        case .system: "Match macOS"
        case .twelveHour: "12-hour"
        case .twentyFourHour: "24-hour"
        }
    }
}

/// How Brim writes a time ("9:04 PM" or "21:04"). The app sets `format` from Settings; every time on screen goes
/// through here, so the switch changes them all.
@MainActor
public enum Clock {
    public static var format: ClockFormat = .system

    /// Your Mac's language and region, with the hour cycle you picked.
    public static func locale(for format: ClockFormat = format, base: Locale = .autoupdatingCurrent) -> Locale {
        guard format != .system else { return base }
        var components = Locale.Components(locale: base)
        components.hourCycle = format == .twentyFourHour ? .zeroToTwentyThree : .oneToTwelve
        return Locale(components: components)
    }

    public static var locale: Locale { locale() }

    /// True when times show 0–23 (the time wheels then have no AM/PM).
    public static func uses24Hour(_ format: ClockFormat = format, base: Locale = .autoupdatingCurrent) -> Bool {
        switch format {
        case .twelveHour: return false
        case .twentyFourHour: return true
        case .system:
            let pattern = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: base) ?? "h"
            return pattern.contains("H") || pattern.contains("k")
        }
    }

    public static func style(calendar: Calendar = .autoupdatingCurrent) -> Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    /// "9:04 PM" / "21:04".
    public static func time(_ date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        date.formatted(style(calendar: calendar))
    }
}
