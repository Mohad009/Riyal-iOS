import Foundation
import RiyalEngine

/// Riyal's inbox file, `Inbox.jsonl`: the only copy of the messages Riyal was handed, since
/// iOS has no SMS inbox to read again. Rules for its lines (and duplicates) live in the
/// engine's `Inbox`; this type only touches the file.
///
/// - Writes are coordinated, so the intent and the app can append at the same moment.
/// - Readable after the first unlock, so the intent can write with the phone locked.
/// - In Application Support, which the device backup includes, on purpose: losing this
///   file loses the history (plan §1a).
struct InboxStore: Sendable {
    let url: URL

    static let shared = InboxStore(
        url: URL.applicationSupportDirectory.appending(path: "Inbox.jsonl")
    )

    /// Adds one line. Never reads or rewrites the rest of the file, so it stays light
    /// enough for the intent's background launch.
    func append(_ entry: InboxEntry) throws {
        try append(contentsOf: [entry])
    }

    /// Adds `entries` in one write: an import of thousands is one coordinated append, not
    /// thousands.
    func append(contentsOf entries: [InboxEntry]) throws {
        guard !entries.isEmpty else { return }
        var line = Data()
        for entry in entries { line.append(try Inbox.line(entry)) }
        try coordinated(writing: true) { url in
            let fm = FileManager.default
            if !fm.fileExists(atPath: url.path) {
                try fm.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                let made = fm.createFile(
                    atPath: url.path,
                    contents: nil,
                    attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
                )
                if !made { throw CocoaError(.fileWriteUnknown) }
            }
            let handle = try FileHandle(forUpdating: url)
            defer { try? handle.close() }
            var data = line
            let end = try handle.seekToEnd()
            if end > 0 {
                // A write cut short leaves no newline; start on a fresh line so only the
                // broken line is lost, not this one too.
                try handle.seek(toOffset: end - 1)
                if try handle.read(upToCount: 1) != Data([0x0A]) { data.insert(0x0A, at: 0) }
                try handle.seekToEnd()
            }
            try handle.write(contentsOf: data)
        }
    }

    /// Every line as written, duplicates included.
    func load() -> Inbox.Decoded {
        // No file yet reads as an empty inbox.
        let data = (try? coordinated(writing: false) { try Data(contentsOf: $0) }) ?? Data()
        return Inbox.decode(data)
    }

    /// The messages, each once, in the order they arrived.
    func entries(senderKey: SenderKey = SenderKey()) -> [InboxEntry] {
        Inbox.unique(load().entries, senderKey: senderKey)
    }

    /// Rewrites the file without duplicates or broken lines. Called by the app, never the
    /// intent.
    func compact(senderKey: SenderKey = SenderKey()) throws {
        try coordinated(writing: true) { url in
            guard let data = try? Data(contentsOf: url) else { return }
            let clean = try Inbox.compacted(data, senderKey: senderKey)
            if clean != data {
                try clean.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
        }
    }

    /// When the Shortcut last handed a message over, for the "Is the Shortcut still on?"
    /// check.
    func lastCaptured() -> Date? {
        load().entries
            .filter { $0.route == .shortcut }
            .map(\.capturedAtMillis)
            .max()
            .map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }

    private func coordinated<T>(writing: Bool, _ body: (URL) throws -> T) throws -> T {
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var result: Result<T, Error>?
        if writing {
            coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { url in
                result = Result { try body(url) }
            }
        } else {
            coordinator.coordinate(readingItemAt: url, options: [], error: &coordinationError) { url in
                result = Result { try body(url) }
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}
