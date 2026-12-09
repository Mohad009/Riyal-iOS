import AppIntents
import Foundation
import RiyalEngine

/// The action the user's Shortcuts automation runs for each bank message. It only appends
/// the message to the inbox; reading it happens when the app opens. Keep this path light:
/// iOS may launch the app in the background, phone locked, just to run it.
struct SaveBankMessageIntent: AppIntent {
    // TODO(M5): localise the title, description, parameters and phrase (AppShortcuts.xcstrings).
    static let title: LocalizedStringResource = "Save Bank Message"
    static let description = IntentDescription(
        "Saves a bank message to Riyal. Riyal reads it the next time it opens."
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Text")
    var text: String

    @Parameter(title: "Sender")
    var sender: String?

    @Parameter(title: "Received At")
    var receivedAt: Date?

    func perform() async throws -> some IntentResult {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return .result() }
        let now = Date()
        try InboxStore.shared.append(InboxEntry(
            sender: sender ?? "",
            body: text,
            atMillis: Self.millis(receivedAt ?? now),
            route: .shortcut,
            capturedAtMillis: Self.millis(now)
        ))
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
