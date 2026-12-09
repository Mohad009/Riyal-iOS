/// One message as the engine reads it: the only thing the engine knows about where
/// messages come from.
///
/// On Android it is built from the system SMS inbox (`SmsReader.readInbox`). On iPhone it
/// comes from Riyal's own inbox, which the Shortcut and the importers fill. Everything
/// after this point is the same engine.
public struct RawSms: Codable, Hashable, Sendable {
    public var id: Int64
    public var sender: String
    public var body: String
    /// When the message was received, in milliseconds since 1970 (as on Android).
    public var atMillis: Int64

    public init(id: Int64, sender: String, body: String, atMillis: Int64) {
        self.id = id
        self.sender = sender
        self.body = body
        self.atMillis = atMillis
    }
}
