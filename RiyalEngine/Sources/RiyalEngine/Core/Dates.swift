import Foundation

/// Port of `core/Dates.kt`: date formatters by pattern, in the app's language, always
/// with Latin digits (Android's `DecimalStyle.STANDARD`), and an Arabic comma in Arabic.
///
/// Patterns are ICU's, which match `java.time`'s for the letters Riyal uses
/// (d, M, y, E, H, h, m, a).
public enum Dates {

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var locale = Locale.current
        var cache: [String: DateFormatter] = [:]
    }

    private static let state = State()

    /// Android `Dates.use(locale)`: nil means the system's.
    public static func use(_ locale: Locale?) {
        state.lock.lock()
        defer { state.lock.unlock() }
        state.locale = locale ?? Locale.current
    }

    public static func pattern(_ pattern: String) -> DateFormatter {
        state.lock.lock()
        defer { state.lock.unlock() }
        let chosen = latinDigits(state.locale)
        let key = chosen.identifier + "\u{0}" + pattern
        if let cached = state.cache[key] { return cached }
        let arabic = chosen.language.languageCode?.identifier == "ar"
        let formatter = DateFormatter()
        formatter.locale = chosen
        formatter.dateFormat = arabic ? pattern.replacingOccurrences(of: ",", with: "\u{060C}") : pattern
        state.cache[key] = formatter
        return formatter
    }

    /// `ar` with `nu=latn`, as Android's `Language.latinDigits` pins it.
    public static func latinDigits(_ locale: Locale) -> Locale {
        guard locale.language.languageCode?.identifier == "ar",
              !locale.identifier.contains("numbers=") else { return locale }
        let base = locale.identifier.split(separator: "@").first.map(String.init) ?? locale.identifier
        return Locale(identifier: base + "@numbers=latn")
    }
}
