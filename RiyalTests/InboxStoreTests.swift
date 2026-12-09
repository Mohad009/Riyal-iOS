import Foundation
import RiyalEngine
import Testing
@testable import Riyal

// Made-up messages only.

private func tempStore() -> InboxStore {
    InboxStore(url: FileManager.default.temporaryDirectory
        .appending(path: "inbox-\(UUID().uuidString)")
        .appending(path: "Inbox.jsonl"))
}

private func entry(_ body: String, at: Int64, route: InboxRoute = .shortcut) -> InboxEntry {
    InboxEntry(sender: "TestBank", body: body, atMillis: at, route: route, capturedAtMillis: at)
}

private let t0: Int64 = 1_765_000_000_000

@Suite struct InboxStoreTests {
    @Test func anEmptyStoreReadsAsNoMessages() {
        let store = tempStore()
        #expect(store.entries().isEmpty)
        #expect(store.lastCaptured() == nil)
    }

    @Test func appendedMessagesReadBackInOrder() throws {
        let store = tempStore()
        try store.append(entry("Purchase of OMR 1.250 at Example Cafe", at: t0))
        try store.append(entry("Salary of OMR 500.000 credited", at: t0 + 60_000))
        #expect(store.entries().map(\.body) == [
            "Purchase of OMR 1.250 at Example Cafe",
            "Salary of OMR 500.000 credited",
        ])
    }

    @Test func aCopyFromAnotherRouteIsShownOnceAndCompactedAway() throws {
        let store = tempStore()
        try store.append(entry("Purchase of OMR 1.250 at Example Cafe", at: t0, route: .smsDb))
        try store.append(entry("Purchase of OMR 1.250 at Example Cafe", at: t0 + 120_000))
        #expect(store.load().entries.count == 2)
        #expect(store.entries().count == 1)
        try store.compact()
        #expect(store.load().entries.count == 1)
    }

    @Test func anAppendAfterABrokenLineIsStillRead() throws {
        let store = tempStore()
        try store.append(entry("one", at: t0))
        let handle = try FileHandle(forWritingTo: store.url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("{\"sender\":\"Test".utf8))
        try handle.close()
        try store.append(entry("two", at: t0 + 60_000))
        let decoded = store.load()
        #expect(decoded.entries.map(\.body) == ["one", "two"])
        #expect(decoded.unreadable == 1)
    }

    @Test func lastCapturedCountsOnlyTheShortcut() throws {
        let store = tempStore()
        try store.append(entry("imported", at: t0 + 600_000, route: .androidBackup))
        try store.append(entry("captured", at: t0))
        #expect(store.lastCaptured() == Date(timeIntervalSince1970: Double(t0) / 1000))
    }

    @Test func theFileIsReadableAfterFirstUnlock() throws {
        let store = tempStore()
        try store.append(entry("one", at: t0))
        let attrs = try FileManager.default.attributesOfItem(atPath: store.url.path)
        let protection = attrs[.protectionKey] as? FileProtectionType
        // The simulator may not report protection; a device must report this class.
        #expect(protection == nil || protection == .completeUntilFirstUserAuthentication)
    }
}
