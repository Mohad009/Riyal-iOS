import RiyalEngine
import SwiftUI

/// What the Shortcut has handed over, newest first, each with what became of it, and the
/// setup guide a tap away: Settings' Live capture (`Page.captured`). Over them, whoever
/// wrote that Riyal doesn't know, each to be added or turned away. It began as the
/// capture-only build's Home.
struct CapturedListView: View {
    @Environment(AppModel.self) private var model
    @State private var messages: [InboxEntry] = []
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let asked = model.newSenders
        // A message shown with its question isn't listed again under it.
        let listed = messages.filter { m in !asked.contains { $0.message == m } }
        List {
            ForEach(asked) { new in
                Section {
                    NewSenderCard(new: new) { model.addNewSender(new.sender) } onRefuse: { model.turnAwaySender(new.sender) }
                }
            }
            Section {
                NavigationLink {
                    LiveCaptureGuideView()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LocalizedStringKey(Words.captureGuide(model.captureHealth)), tableName: "IOS")
                            Text(verbatim: Words.capture(model.captureHealth, last: messages.first?.capturedAtMillis))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "tray.and.arrow.down")
                    }
                }
            }
            // Whether the widget can be given figures (M17: it only ever said to open
            // Riyal), said where the rest of what arrives from outside the app is.
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("widget_reach_title", tableName: "IOS")
                        widgetReach.font(.footnote).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: WidgetShare.reach == .unreachable
                          ? "exclamationmark.triangle" : "square.grid.2x2")
                        .foregroundStyle(WidgetShare.reach == .unreachable ? Color.orange : Color.accentColor)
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
                    Text(LocalizedStringKey(model.captureHealth == .waiting ? "capture_waiting_detail" : "capture_empty_body"),
                         tableName: "IOS")
                }
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(listed, id: \.self) { CapturedRow(message: $0) }
            }
        }
        .listSectionSpacing(.compact)
        .navigationTitle(Text("set_capture", tableName: "IOS"))
        // Pulled down, it reads what is new, as every tab does.
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
            await load()
        }
        .task(id: phase) {
            if phase == .active { await load() }
        }
    }

    private var widgetReach: Text {
        switch WidgetShare.reach {
        case .reachable(renamed: false): Text("widget_reach_ok", tableName: "IOS")
        case .reachable(renamed: true): Text("widget_reach_renamed", tableName: "IOS")
        case .unreachable: Text("widget_reach_none", tableName: "IOS")
        }
    }

    private func load() async {
        let inbox = model.inbox
        let captured = await Task.detached(priority: .userInitiated) {
            try? inbox.compact()
            return Array(inbox.entries().filter { $0.route == .shortcut }.reversed())
        }.value
        if captured != messages { messages = captured }
        await model.refreshCaptureHealth()
    }
}

/// One message as it was handed over, and what Riyal did with it. A message that made no
/// record used to sit here with no word of why, so a test sent from a friend's phone, which
/// is never read, looked like a fault (M21).
private struct CapturedRow: View {
    let message: InboxEntry

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors

    var body: some View {
        let became = said
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: message.sender.kIsBlank ? Words.string("capture_unknown_sender") : message.sender)
                .riyalFont(.headline, weight: 500)
            Text(verbatim: message.body)
                .riyalFont(.body)
                .ownDirection(message.body)
            Text(verbatim: Dates.pattern("d MMM yyyy, h:mm a")
                .string(from: Date(timeIntervalSince1970: Double(message.atMillis) / 1000)))
                .riyalFont(.caption1)
                .foregroundStyle(colors.onSurfaceVariant)
            Label {
                Text(verbatim: became.words)
            } icon: {
                Image(systemName: became.symbol).foregroundStyle(became.tint)
            }
            .labelStyle(.inline)
            .riyalFont(.footnote)
            .foregroundStyle(colors.onSurfaceVariant)
            .padding(.top, 2)
        }
        .accessibilityElement(children: .combine)
    }

    private var said: (symbol: String, tint: Color, words: String) {
        let left = "minus.circle"
        switch model.outcome(of: message) {
        case .read(let notice):
            return ("checkmark.circle.fill", colors.success, CaptureNotifier.text(notice))
        case .nothing:
            return ("checkmark.circle", colors.onSurfaceVariant, Words.string("captured_nothing"))
        case .waiting:
            return ("clock", colors.onSurfaceVariant,
                    Words.string(model.isScanning ? "captured_reading" : "captured_waiting"))
        case .noSender:
            return ("exclamationmark.triangle", colors.error, Words.string("captured_no_sender"))
        case .notRead(.ADVERT):
            return (left, colors.onSurfaceVariant, Words.string("captured_advert"))
        case .notRead(.IGNORED):
            return (left, colors.onSurfaceVariant, Words.string("captured_ignored"))
        case .notRead(let status):
            // Another message of a sender asked about at the top, or one with no money in it
            // from someone Riyal doesn't know.
            let sender = message.sender.kTrim.lowercased()
            if model.newSenders.contains(where: { $0.id == sender }) {
                return ("questionmark.circle", colors.primary, Words.string("captured_new_sender"))
            }
            return (left, colors.onSurfaceVariant,
                    Words.string(status == .PHONE ? "captured_phone" : "captured_left_out"))
        }
    }
}
