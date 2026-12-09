/// The form of a sender used to tell whether two messages came from the same place.
///
/// Android compares senders as `sender.trim().lowercase()`; this does the same, and adds
/// an alias table, because each route may name one bank differently (the Shortcut can
/// hand over a display name where an export has the sender ID). The table maps one
/// normalised name to another; it is filled once the iPhone spike shows what the
/// Shortcut gives.
public struct SenderKey: Sendable {
    public var aliases: [String: String]

    public init(aliases: [String: String] = [:]) {
        var normalised: [String: String] = [:]
        for (from, to) in aliases { normalised[Self.basic(from)] = Self.basic(to) }
        self.aliases = normalised
    }

    public func of(_ sender: String) -> String {
        let key = Self.basic(sender)
        return aliases[key] ?? key
    }

    /// Android's own comparison form.
    public static func basic(_ sender: String) -> String {
        sender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
