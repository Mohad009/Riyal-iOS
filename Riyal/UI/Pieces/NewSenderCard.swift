import RiyalEngine
import SwiftUI

/// "New sender: ExamplePay", its message, and the one thing to say about it: add it, or it
/// isn't the user's bank. The same card at the top of Home, on the setup's accounts page and
/// beside the message under Live capture.
///
/// The message says it best, so it is shown as it came; what adding does is one line.
struct NewSenderCard: View {
    let new: NewSender
    let onAdd: () -> Void
    let onRefuse: () -> Void

    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: RowBadge.gap) {
                // Beside three lines of the largest text the circle only takes their room.
                if !typeSize.isAccessibilitySize {
                    RowBadge(symbol: "building.columns", ink: colors.primary, fill: colors.primaryContainer)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: Words.string("new_sender_title", new.sender))
                        .riyalFont(.headline, weight: 500)
                    Text("new_sender_body", tableName: "IOS")
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
            }
            .accessibilityElement(children: .combine)
            BankMessage(new.message.body, lines: 4)
            NewSenderAnswers(onAdd: onAdd, onRefuse: onRefuse)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("new-sender")
    }
}

/// The two answers alone, for a page that already shows the message (Live capture).
struct NewSenderAnswers: View {
    let onAdd: () -> Void
    let onRefuse: () -> Void

    var body: some View {
        Answers {
            QuietAnswer(Text("setup_not_my_bank"), action: onRefuse)
                .accessibilityIdentifier("new-sender-refuse")
            Button(action: onAdd) { Text("new_sender_add", tableName: "IOS") }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("new-sender-add")
        }
    }
}

/// A bank's message in its own words, in the box every page gives one. Written from its own
/// side: an Arabic message on an English page stood at the left, its lines ragged on the
/// side it is read from.
struct BankMessage: View {
    let text: String
    /// Cut after this many lines; nil shows it whole.
    let lines: Int?
    /// Quoted beside what the page is about, not the thing to read on it.
    let quiet: Bool

    @Environment(\.riyal) private var colors

    init(_ text: String, lines: Int? = nil, quiet: Bool = false) {
        self.text = text
        self.lines = lines
        self.quiet = quiet
    }

    var body: some View {
        Text(verbatim: text)
            .riyalFont(quiet ? .footnote : .subheadline)
            .foregroundStyle(quiet ? colors.onSurfaceVariant : colors.onSurface)
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
            .ownDirection(text)
            .padding(12)
            .background(colors.surfaceContainerLowest, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(colors.outlineVariant))
    }
}

extension View {
    /// Text the user or a bank wrote, set from the side its first letter is read from,
    /// whatever the page's own direction, across the width it is given.
    func ownDirection(_ text: String) -> some View {
        multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .environment(\.layoutDirection, text.startsRightToLeft ? .rightToLeft : .leftToRight)
    }
}

extension String {
    /// Whether its first letter is one read from the right (Arabic, here). Figures and marks
    /// before it say nothing.
    var startsRightToLeft: Bool {
        for c in unicodeScalars where c.properties.isAlphabetic {
            switch c.value {
            case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: return true
            default: return false
            }
        }
        return false
    }
}
