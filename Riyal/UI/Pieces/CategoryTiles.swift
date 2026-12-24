import RiyalEngine
import SwiftUI

/// The one category picker, everywhere a category is chosen: every category for the side of
/// the ledger in three rows that scroll sideways together, in the order the user files into
/// most, so the likeliest three are the first column and nothing is folded away behind a
/// "Show all" (the owner, 2026-12-23: sideways, as Android has it, and no tick).
///
/// Android's rows were turned down here once (M17), for looking scattered: every chip its
/// own width, no two of them in line, cut off at both edges. So these stand in columns,
/// each as wide as its longest name, and a swipe comes to rest on a whole column (but in
/// Arabic, `RestsOnColumns`): only the far edge cuts one, which is what says there are more.
///
/// The chosen one is filled with the accent, and nothing else about it changes: no tick, no
/// new size, so a tap moves nothing.
///
/// It sets no margins of its own. The columns start where the rows above and below do and
/// run on under the card's edge, which does the cutting.
struct CategoryTiles: View {
    let type: TxnType
    let selected: Set<String>
    let use: [String: Int]
    let onTap: (String) -> Void

    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.layoutDirection) private var direction
    @ScaledMetric(relativeTo: .subheadline) private var iconSize: CGFloat = 20
    /// It has been put on the chosen one's column. Scrolling away and back must not do it again.
    @State private var opened = false

    static let ROWS = 3

    /// One category at a time; "" is none yet.
    init(type: TxnType, selected: String, use: [String: Int], onSelect: @escaping (String) -> Void) {
        self.init(type: type, several: selected.isEmpty ? [] : [selected], use: use, onToggle: onSelect)
    }

    /// Several can be chosen, as a budget's are: a tap adds one or takes it off.
    init(type: TxnType, several selected: Set<String>, use: [String: Int], onToggle: @escaping (String) -> Void) {
        self.type = type
        self.selected = selected
        self.use = use
        onTap = onToggle
    }

    var body: some View {
        let columns = Self.columns(Stats.rankCategories(Categories.forType(type), use))
        // The row's place is only ever given to it, never read back: `scrollPosition(id:)` also
        // writes where the row has got to, which drew the picker again and put the row on that
        // column in the middle of a swipe (M23).
        ScrollViewReader { row in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(columns, id: \.first!.id) { c in
                        if typeSize.isAccessibilitySize {
                            // Names too long for one line there: a column takes nearly all of
                            // the width, its names wrapped, and the next one's edge shows past it
                            // (any narrower, and "Groceries" broke).
                            tiles(c).containerRelativeFrame(.horizontal) { width, _ in width * 0.94 }
                        } else {
                            tiles(c).fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .modifier(RestsOnColumns(on: direction == .leftToRight))
            .scrollClipDisabled()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("categories")
            // The other side of the ledger is another list: a new row, from its start.
            .id(type)
            // Opened on a record already filed, it shows where. Only as it opens: a tapped one
            // is on the screen, and must not move under the finger. Once the row has been laid
            // out: any sooner, the place is lost.
            .onAppear {
                guard !opened else { return }
                opened = true
                guard let first = Self.opening(columns, selected), first != columns.first?.first?.id else { return }
                DispatchQueue.main.async { row.scrollTo(first, anchor: .leading) }
            }
        }
    }

    /// Down the columns, three to each.
    static func columns(_ cats: [RiyalEngine.Category]) -> [[RiyalEngine.Category]] {
        stride(from: 0, to: cats.count, by: ROWS).map { Array(cats[$0..<min($0 + ROWS, cats.count)]) }
    }

    /// The column to open on: the chosen one's, or the first. Other is what a form starts on
    /// before anything is chosen, and it stands last: opening there would hide the likeliest.
    static func opening(_ columns: [[RiyalEngine.Category]], _ selected: Set<String>) -> String? {
        let chosen = selected.subtracting([Categories.DEFAULT_EXPENSE, Categories.DEFAULT_INCOME])
        let at = columns.first { $0.contains { chosen.contains($0.id) } } ?? columns.first
        return at?.first?.id
    }

    private func tiles(_ column: [RiyalEngine.Category]) -> some View {
        VStack(spacing: 8) {
            ForEach(column, id: \.id) { tile($0) }
        }
    }

    /// One category: its icon and its name, on one line but at the largest text.
    private func tile(_ c: RiyalEngine.Category) -> some View {
        let chosen = selected.contains(c.id)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button { onTap(c.id) } label: {
            HStack(spacing: 8) {
                // It grows with the words, but not past what leaves them room.
                CategoryGlyph(categoryId: c.id, color: chosen ? colors.onPrimary : colors.category(c.id))
                    .frame(width: min(iconSize, 34), height: min(iconSize, 34))
                Text(verbatim: c.name)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    .multilineTextAlignment(.leading)
            }
            .riyalFont(.subheadline, weight: 500)
            .foregroundStyle(chosen ? colors.onPrimary : colors.onSurface)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(chosen ? colors.primary : colors.secondaryContainer, in: shape)
            .contentShape(shape)
        }
        // Not `.plain`: a List row's own tap, beside the tiles, fires every plain button in it.
        .buttonStyle(.borderless)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("category-" + c.id)
    }
}

/// A swipe rests with a column at the start. Not in a right-to-left screen: iOS 27 works out
/// the column's place there as if it were left to right, and every swipe, and the picker opened
/// on the chosen one, stopped with a column some 80 points off the edge (seen again in M23 with
/// nothing else setting the row's place, so it is iOS's own).
private struct RestsOnColumns: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.scrollTargetBehavior(.viewAligned) } else { content }
    }
}
