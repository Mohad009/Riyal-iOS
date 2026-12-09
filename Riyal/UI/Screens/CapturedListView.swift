import RiyalEngine
import SwiftUI

/// Spike screen: lists what the App Intent has saved, newest first. Replaced by the real
/// Home screen once the engine is ported.
struct CapturedListView: View {
    @State private var messages: [RawSms] = []
    @Environment(\.scenePhase) private var phase

    var body: some View {
        NavigationStack {
            List(messages, id: \.self) { msg in
                VStack(alignment: .leading, spacing: 4) {
                    Text(msg.sender.isEmpty ? "Unknown sender" : msg.sender)
                        .font(.headline)
                    Text(msg.body)
                    Text(Date(timeIntervalSince1970: Double(msg.atMillis) / 1000),
                         format: .dateTime)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .overlay {
                if messages.isEmpty {
                    ContentUnavailableView(
                        "No messages yet",
                        systemImage: "tray",
                        description: Text("Run “Save Bank Message” from the Shortcuts app.")
                    )
                }
            }
            .navigationTitle("Captured")
            .refreshable { load() }
        }
        .onAppear(perform: load)
        .onChange(of: phase) { _, now in
            if now == .active { load() }
        }
    }

    private func load() {
        messages = Array(Inbox.readAll().reversed())
    }
}
