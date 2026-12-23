import AppIntents
import Foundation
import RiyalEngine

/// The action the user's Shortcuts automation runs for each bank message. It appends the
/// message to the inbox first, so it is kept whatever happens next, then reads it at once
/// and says what it was in a notification (M11; `AppModel.readCaptured`). iOS may launch
/// the app in the background, phone locked, just to run it, and gives it little time: the
/// read takes only what is new, and one cut short is done again when the app opens.
struct SaveBankMessageIntent: AppIntent {
    // TODO(M5): localise the title, description, parameters and phrase (AppShortcuts.xcstrings).
    static let title: LocalizedStringResource = "Save Bank Message"
    static let description = IntentDescription(
        "Saves a bank message to Riyal and reads it."
    )
    static let openAppWhenRun: Bool = false

    /// Optional, so that a run with nothing in it still reaches `perform` and can be said
    /// (M21): were it required, Shortcuts would ask for it, or stop, and Riyal never hear.
    @Parameter(title: "Text")
    var text: String?

    @Parameter(title: "Sender")
    var sender: String?

    @Parameter(title: "Received At")
    var receivedAt: Date?

    @MainActor
    func perform() async throws -> some IntentResult {
        let now = Date()
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            await AppModel.shared.capturedNothing(now: Self.millis(now))
            return .result()
        }
        let entry = InboxEntry(
            sender: sender ?? "",
            body: text,
            atMillis: Self.millis(receivedAt ?? now),
            route: .shortcut,
            capturedAtMillis: Self.millis(now)
        )
        // Saved first: a read that fails or is cut short leaves the message for the next.
        try InboxStore.shared.append(entry)
        await AppModel.shared.readCaptured(entry)
        return .result()
    }

    static func millis(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }
}

/// Makes the action show up in Shortcuts as soon as the app is installed.
struct RiyalShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SaveBankMessageIntent(),
            phrases: ["Save a bank message in \(.applicationName)"],
            shortTitle: "Save Bank Message",
            systemImageName: "tray.and.arrow.down"
        )
    }
}
