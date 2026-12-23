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

    func show(_ text: String, action: String? = nil, perform: (() -> Void)? = nil) {
        current = Notice(text: text, action: action, perform: perform)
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
    /// Raised this much more, past a bar this view's own safe area doesn't know (the tab bar).
    var lift: CGFloat = 0

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let notice = notices.current {
                Toast(notice: notice) { notices.dismiss(notice.id) }
                    .id(notice.id)
                    // As wide as the cards: the system's margin, which grows on the larger iPhones.
                    .padding(.horizontal, .cardMargin)
                    .padding(.bottom, 8 + lift)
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
        .background(colors.surfaceContainerHighest, in: .rect(cornerRadius: .cardCorner, style: .continuous))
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
    /// Shows `notices` over the foot of this view, `lift` points higher.
    func notices(_ notices: Notices, lift: CGFloat = 0) -> some View {
        modifier(ToastHost(notices: notices, lift: lift))
    }

    /// Reports this view's bottom safe area as it changes (the tab bar's height, inside a tab).
    func bottomInset(_ report: @escaping (CGFloat) -> Void) -> some View {
        background(GeometryReader { g in
            Color.clear
                .onAppear { report(g.safeAreaInsets.bottom) }
                .onChange(of: g.safeAreaInsets.bottom) { _, inset in report(inset) }
        })
    }
}
