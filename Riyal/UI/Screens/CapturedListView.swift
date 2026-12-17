import RiyalEngine
import SwiftUI

/// What the Shortcut has handed over, newest first, with the setup guide a tap away:
/// Settings' Live capture (`Page.captured`). It began as the capture-only build's Home.
struct CapturedListView: View {
    @State private var messages: [InboxEntry] = []
    @State private var lastCaptured: Date?
    @Environment(\.scenePhase) private var phase

    var body: some View {
        List {
            Section {
                NavigationLink {
                    LiveCaptureGuideView()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("capture_guide_title", tableName: "IOS")
                            status.font(.footnote).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "tray.and.arrow.down")
                    }
                }
            }
            // Nothing yet: said in the list, under its first section, wherever that ends.
            if messages.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("capture_empty_title", tableName: "IOS")
                    } icon: {
                        Image(systemName: "tray")
                    }
                } description: {
                    Text("capture_empty_body", tableName: "IOS")
                }
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(messages, id: \.self) { msg in
                    VStack(alignment: .leading, spacing: 4) {
                        Group {
                            if msg.sender.isEmpty {
                                Text("capture_unknown_sender", tableName: "IOS")
                            } else {
                                Text(verbatim: msg.sender)
                            }
                        }
                        .font(.headline)
                        Text(verbatim: msg.body)
                        Text(Date(timeIntervalSince1970: Double(msg.atMillis) / 1000), format: .dateTime)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(Text("app_captured_title", tableName: "IOS"))
        .refreshable { load() }
        .onAppear(perform: load)
        .onChange(of: phase) { _, now in
            if now == .active { load() }
        }
    }

    private var status: Text {
        guard let lastCaptured else { return Text("capture_never", tableName: "IOS") }
        let when = lastCaptured.formatted(.relative(presentation: .named))
        return Text(String(format: String(localized: "capture_last_at", table: "IOS"), when))
    }

    private func load() {
        let store = InboxStore.shared
        try? store.compact()
        messages = Array(store.entries().reversed())
        lastCaptured = store.lastCaptured()
    }
}
