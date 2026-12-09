import Foundation
import RiyalEngine

/// The engine's words: an Android-style key looked up in `Localizable` (generated from
/// Android's strings), then in `IOS` (the iOS-only strings), in the app's language.
/// Attached to `Verbose.shared` at launch, so the activity log and Review's reasons read
/// in English or Arabic as the app does.
struct AppStrings: VerboseStrings {
    static let tables = ["Localizable", "IOS"]

    /// The format for `key`, or nil when neither table has it.
    static func format(_ key: String) -> String? {
        for table in tables {
            let found = Bundle.main.localizedString(forKey: key, value: "\u{0}", table: table)
            if found != "\u{0}" { return found }
        }
        return nil
    }

    func string(_ key: String, _ args: [CVarArg]) -> String {
        guard let format = AppStrings.format(key) else { return key }
        return args.isEmpty ? format : String(format: format, locale: AppStrings.locale, arguments: args)
    }

    /// Plurals are variations in the string catalogue; formatting with the count picks one.
    func plural(_ key: String, _ n: Int) -> String {
        guard let format = AppStrings.format(key) else { return "\(n)" }
        return String(format: format, locale: AppStrings.locale, n)
    }

    /// The app's language with Latin digits, as Riyal writes every number.
    static var locale: Locale { Dates.latinDigits(Locale.current) }
}
