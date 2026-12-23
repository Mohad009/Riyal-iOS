import SwiftUI

/// The answers under a question in a card: at its end, one size on every page (they were at
/// the end on Needs review, at the start and smaller on Subscriptions), the one that does
/// something last and tinted, the way out before it in grey. One under another at the
/// largest text sizes, where side by side they broke words.
struct Answers<Buttons: View>: View {
    @ViewBuilder let buttons: () -> Buttons

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stack = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        stack { buttons() }
            .buttonBorderShape(.capsule)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// The answer that turns the question away: grey, so it never outshines the other while
/// that one still waits for something to be picked.
struct QuietAnswer: View {
    let title: Text
    let action: () -> Void

    @Environment(\.riyal) private var colors

    init(_ title: Text, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        // The words in the text's own colour: the style would draw them in the grey too.
        Button(action: action) { title.foregroundStyle(colors.onSurface) }
            .buttonStyle(.bordered)
            .tint(Color(uiColor: .systemGray))
    }
}
