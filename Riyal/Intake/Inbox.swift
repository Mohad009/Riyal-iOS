import Foundation
import RiyalEngine

/// Riyal's own copy of the bank messages. iOS gives apps no SMS inbox to re-read, so this
/// file is the source of truth: one JSON object per line, append-only, so the App Intent
/// can add a message without rewriting the file.
///
/// Readable after the first unlock, so the intent can write while the phone is locked.
/// Kept in the device backup on purpose: losing it loses the history (see the plan, §1a).
enum Inbox {
    static var url: URL {
        URL.applicationSupportDirectory.appending(path: "Inbox.jsonl")
    }

    static func append(_ msg: RawSms) throws {
        let fm = FileManager.default
        try fm.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if !fm.fileExists(atPath: url.path) {
            fm.createFile(
                atPath: url.path,
                contents: nil,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
            )
        }
        var line = try JSONEncoder().encode(msg)
        line.append(0x0A)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
    }

    static func readAll() -> [RawSms] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(RawSms.self, from: $0) }
    }
}
