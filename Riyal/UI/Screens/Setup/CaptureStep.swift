import RiyalEngine
import SwiftUI

/// The setup's second step on iOS: make the Shortcuts automation, then see a message reach
/// Riyal through it, and allow the notifications that say what each message was (M11).
/// The guide's steps, then a line that waits for the first message the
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

    var body: some View {
        List {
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
                    Text("setup_capture_later_note", tableName: "IOS")
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                        .multilineTextAlignment(.center)
                    Button(action: onContinue) {
                        Text("setup_capture_later", tableName: "IOS")
                            .riyalFont(.headline, weight: 500)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("setup-continue")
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
            .padding(.horizontal, 20)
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
