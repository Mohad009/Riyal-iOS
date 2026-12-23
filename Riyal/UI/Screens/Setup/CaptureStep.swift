import RiyalEngine
import SwiftUI

/// The setup's second step on iOS: make the Shortcuts automation, then see a message reach
/// Riyal through it, and allow the notifications that say what each message was (M11).
/// What it is in a sentence, the guide, then a line that waits for the first message the
/// Shortcut hands over (checked every two seconds while Riyal is on screen; the user is
/// in Shortcuts or Messages meanwhile, so it is usually there on their return).
struct SetupCaptureStep: View {
    let onContinue: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.scenePhase) private var scenePhase

    /// When the step opened: a message after this is the test, one before means the
    /// automation was already made.
    @State private var openedAt = Int64((Date().timeIntervalSince1970 * 1000).rounded())
    @State private var seenStamp: Date?
    @State private var last: InboxEntry?
    /// The Shortcut has run since the step opened, with no text in it: ▶, most likely.
    @State private var ranEmpty = false

    var body: some View {
        List {
            // Headed like the steps before and after it.
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("capture_guide_title", tableName: "IOS").riyalFont(.title2, weight: 700)
                    Text("capture_guide_intro", tableName: "IOS")
                        .riyalFont(.subheadline)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            }
            LiveCaptureGuideSections()
            Section {
                status
            } header: {
                Text("setup_capture_test_title", tableName: "IOS")
            } footer: {
                if last == nil {
                    Text("setup_capture_test_body", tableName: "IOS")
                }
            }
            // Asked here, once, with the reason: what each message was, as it arrives.
            Section {
                NoticePermissionRow()
            } header: {
                Text("notif_setup_title", tableName: "IOS")
            } footer: {
                Text("notif_setup_reason", tableName: "IOS")
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if last == nil {
                    // Riyal can't see whether it was made, so the user says so, and Home
                    // takes their word instead of saying it isn't on (M21).
                    Button {
                        model.captureMade()
                        onContinue()
                    } label: {
                        Text("capture_made", tableName: "IOS")
                            .riyalFont(.headline, weight: 500)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("setup-continue")
                    Button(action: onContinue) {
                        Text("setup_capture_later", tableName: "IOS")
                            .riyalFont(.headline, weight: 500)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("setup-later")
                } else {
                    Button(action: onContinue) {
                        Text("setup_continue")
                            .riyalFont(.headline, weight: 500)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("setup-continue")
                }
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.horizontal, .cardMargin)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await model.refreshNoticeStatus()
            while !Task.isCancelled {
                let stamp = model.inboxStamp
                if stamp != seenStamp {
                    seenStamp = stamp
                    last = await model.lastShortcutMessage()
                }
                let empty = model.prefs.captureEmptyAt >= openedAt
                if empty != ranEmpty { ranEmpty = empty }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        .sensoryFeedback(.success, trigger: arrivedNow)
        .onChange(of: arrivedNow) { _, now in
            if now { AccessibilityNotification.Announcement(Words.string("setup_capture_on")).post() }
        }
    }

    private var arrivedNow: Bool {
        (last?.capturedAtMillis ?? 0) >= openedAt
    }

    @ViewBuilder private var status: some View {
        if let last {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    if arrivedNow {
                        Text(verbatim: Words.string("setup_capture_arrived",
                                                    last.sender.isEmpty ? Words.string("capture_unknown_sender") : last.sender))
                    } else {
                        Text("setup_capture_on", tableName: "IOS")
                        Text(verbatim: Words.string("capture_last_at", lastAt(last).formatted(.relative(presentation: .named))))
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                }
                .riyalFont(.body)
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(colors.success)
            }
        } else {
            if ranEmpty {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("capture_blank_title", tableName: "IOS").riyalFont(.body)
                        Text("capture_blank_body", tableName: "IOS")
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                } icon: {
                    Image(systemName: "info.circle").foregroundStyle(colors.primary)
                }
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 12) {
                ProgressView()
                Text("setup_capture_waiting", tableName: "IOS")
                    .riyalFont(.body)
                    .foregroundStyle(colors.onSurfaceVariant)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func lastAt(_ entry: InboxEntry) -> Date {
        Date(timeIntervalSince1970: Double(entry.capturedAtMillis) / 1000)
    }
}
