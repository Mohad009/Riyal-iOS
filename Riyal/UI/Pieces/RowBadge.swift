import RiyalEngine
import SwiftUI

/// The circle at the head of a row, one size on every page with one gap after it, so the
/// names under each other start on one line wherever the user looks (they were 36, 38 and 40
/// points wide with 10, 12 or 14 after them, 2026-12-23). It grows with the text beside it, up
/// to a half more: at the largest sizes the words need the room.
struct RowBadge: View {
    /// What the circle holds: a category's own icon and colours, or a symbol.
    enum Mark {
        case category(String)
        case symbol(String, ink: Color, fill: Color)
    }

    /// From the circle to the words.
    static let gap: CGFloat = 12
    /// The circle at the standard text size.
    static let size: CGFloat = 40

    let mark: Mark

    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = RowBadge.size

    init(categoryId: String) {
        mark = .category(categoryId)
    }

    init(symbol: String, ink: Color, fill: Color) {
        mark = .symbol(symbol, ink: ink, fill: fill)
    }

    var body: some View {
        let size = Self.shown(scaled)
        switch mark {
        case .category(let id):
            CategoryBadge(categoryId: id, size: size)
        case .symbol(let name, let ink, let fill):
            Image(systemName: name)
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(ink)
                .frame(width: size, height: size)
                .background(fill, in: .circle)
        }
    }

    /// The circle's size for a metric scaled from `size`.
    static func shown(_ scaled: CGFloat) -> CGFloat { min(scaled, size * 1.5) }
}

/// A button's words under rows that have a badge: its symbol in the middle of the badge's
/// column, so the words start where the words above do (a `Label`'s own column is
/// narrower, and they stood 12 points to the side).
struct RowAction: View {
    let symbol: String
    let title: Text

    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = RowBadge.size

    var body: some View {
        HStack(spacing: RowBadge.gap) {
            // In a link as in a button, the symbol is what is coloured.
            Image(systemName: symbol)
                .foregroundStyle(.tint)
                .frame(width: RowBadge.shown(scaled))
                .accessibilityHidden(true)
            title
        }
    }
}
