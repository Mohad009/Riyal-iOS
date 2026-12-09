import Foundation

/// How a message reached Riyal's inbox. iOS has no SMS inbox to re-read, so the inbox
/// is filled from several places, and one message can come through more than one.
public enum InboxRoute: String, Codable, Sendable, CaseIterable {
    /// The user's Shortcuts automation, through the Save Bank Message intent.
    case shortcut
    /// An Android Riyal backup that carried message text.
    case androidBackup
    /// Messages pasted into Riyal.
    case paste
    /// A file from a message exporter (iMazing, imessage-exporter).
    case export
    /// `sms.db` from an iPhone backup.
    case smsDb
}

/// One line of `Inbox.jsonl`: a message as it arrived, never edited afterwards.
public struct InboxEntry: Codable, Hashable, Sendable {
    /// Exactly as it was handed over. The engine's ids hash it, so it is not normalised.
    public var sender: String
    public var body: String
    /// When the message was received (or, for the Shortcut, when it ran), ms since 1970.
    public var atMillis: Int64
    public var route: InboxRoute
    /// When Riyal stored it, ms since 1970.
    public var capturedAtMillis: Int64

    public init(sender: String, body: String, atMillis: Int64, route: InboxRoute, capturedAtMillis: Int64) {
        self.sender = sender
        self.body = body
        self.atMillis = atMillis
        self.route = route
        self.capturedAtMillis = capturedAtMillis
    }

    enum CodingKeys: String, CodingKey {
        case sender, body, route
        case atMillis = "at"
        case capturedAtMillis = "captured"
    }
}
