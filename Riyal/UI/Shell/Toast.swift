import SwiftUI

/// One notice: what happened, and at most one thing to do about it ("Undo").
struct Notice: Identifiable {
    let id = UUID()
    let text: String
    var action: String?
    var perform: (() -> Void)?

    /// How long it stays: Material's short time, or its long one when there is something
    /// to do, so the button can be reached.
    var seconds: Double { action == nil ? 4 : 10 }
}

/// The app's notices, one at a time, newest wins. Android's `SnackbarHostState` behind
/// `NoticeHost`, held once for every tab so a notice outlives the screen that raised it.
@MainActor
@Observable
final class Notices {
    private(set) var current: Notice?
    /// The newest notice raised while a sheet that covers the notices is up (the scan
    /// sheet), shown once it has gone rather than timing out unseen underneath it.
    private var waiting: Notice?

    /// Set while such a sheet is up; the notice already showing waits with it.
    var held = false {
        didSet {
            guard held != oldValue else { return }
            if held {
                if let c = current { waiting = c; current = nil }
            } else if let w = waiting {
                waiting = nil
                current = w
            }
        }
    }

    func show(_ text: String, action: String? = nil, perform: (() -> Void)? = nil) {
        let notice = Notice(text: text, action: action, perform: perform)
        if held {
            waiting = notice
        } else {
            current = notice
        }
        AccessibilityNotification.Announcement(text).post()
    }

    func dismiss(_ id: UUID) {
        if current?.id == id { current = nil }
    }
}

/// Where notices show, over the foot of the screen: Android's `NoticeHost`. iOS has no
/// snackbar, so this is a small toast in the theme's own colours (its highest surface,
/// with the theme's text and accent), never the inverse ones, lifted by its shadow. It goes
/// by itself after its time, or sooner with a swipe sideways or down.
struct ToastHost: ViewModifier {
    let notices: Notices

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let notice = notices.current {
                Toast(notice: notice) { notices.dismiss(notice.id) }
                    .id(notice.id)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: notices.current?.id)
    }
}

private struct Toast: View {
    let notice: Notice
    let dismiss: () -> Void

    @Environment(\.riyal) private var colors
    @State private var drag: CGSize = .zero

    var body: some View {
        HStack(spacing: 12) {
            Text(verbatim: notice.text)
                .riyalFont(.subheadline)
                .foregroundStyle(colors.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let action = notice.action {
                Button {
                    notice.perform?()
                    dismiss()
                } label: {
                    Text(verbatim: action).riyalFont(.subheadline, weight: 600)
                }
                .foregroundStyle(colors.primary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(colors.surfaceContainerHighest, in: .rect(cornerRadius: 12))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        .offset(x: drag.width, y: max(0, drag.height))
        .opacity(1 - min(0.6, abs(drag.width) / 300))
        .gesture(
            DragGesture()
                .onChanged { drag = $0.translation }
                .onEnded { end in
                    if abs(end.translation.width) > 80 || end.translation.height > 40 {
                        dismiss()
                    } else {
                        withAnimation(.snappy) { drag = .zero }
                    }
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAction(.escape, dismiss)
        .task {
            try? await Task.sleep(for: .seconds(notice.seconds))
            dismiss()
        }
        .accessibilityIdentifier("toast")
    }
}

extension View {
    /// Shows `notices` over the foot of this view.
    func notices(_ notices: Notices) -> some View {
        modifier(ToastHost(notices: notices))
    }
}
