import RiyalEngine
import SwiftUI

/// The one category picker, everywhere a category is chosen: the categories for the side of
/// the ledger as tiles of one width, two to a row (one at the largest text sizes), in the
/// order the user files into most. The six used most show first, with the chosen one among
/// them, and the rest are a tap away (M17: three rows scrolling sideways, each chip its own
/// width, read as scattered and were cut off at the edges).
///
/// Choosing moves nothing (M21). A tile is the same size chosen or not: its name keeps one
/// weight, and the tick sits on its icon rather than beside the name, which it pushed onto a
/// second line. The first few stay the same few until the picker closes.
///
/// It sets no margins of its own: in a form it takes the row's, so the tiles start and end
/// where the rows above and below do.
struct CategoryTiles: View {
    let type: TxnType
    let selected: Set<String>
    let use: [String: Int]
    /// Several can be chosen, as a budget's are: a tap adds a tile or takes it off, and every
    /// chosen one shows without Show all.
    let several: Bool
    let onTap: (String) -> Void

    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var iconSize: CGFloat = 20
    @State private var showingAll = false
    /// Chosen from beyond the first few: kept among them, so a tap elsewhere takes no tile away.
    @State private var kept: Set<String> = []

    /// Shown before "Show all": three rows.
    private static let FEW = 6

    /// One category at a time; "" is none yet.
    init(type: TxnType, selected: String, use: [String: Int], onSelect: @escaping (String) -> Void) {
        self.type = type
        self.selected = selected.isEmpty ? [] : [selected]
        self.use = use
        several = false
        onTap = onSelect
    }

    init(type: TxnType, several selected: Set<String>, use: [String: Int], onToggle: @escaping (String) -> Void) {
        self.type = type
        self.selected = selected
        self.use = use
        several = true
        onTap = onToggle
    }

    var body: some View {
        let cats = Stats.rankCategories(Categories.forType(type), use)
        let few = Self.few(cats, selected, kept, several: several)
        // Folding away only two would save nothing.
        let folds = cats.count > Self.FEW + 2 && (showingAll || few.count < cats.count)
        let shown = showingAll || !folds ? cats : few
        let columns = typeSize.isAccessibilitySize ? 1 : 2
        let rows = stride(from: 0, to: shown.count, by: columns).map { Array(shown[$0..<min($0 + columns, shown.count)]) }
        VStack(alignment: .leading, spacing: 8) {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(rows, id: \.first!.id) { row in
                    GridRow {
                        ForEach(row, id: \.id) { c in tile(c) }
                        if row.count < columns {
                            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
            if folds {
                Button {
                    withAnimation(.snappy) { showingAll.toggle() }
                } label: {
                    Text(showingAll ? "cats_show_fewer_ios" : "cats_show_all_ios", tableName: "IOS")
                        .riyalFont(.subheadline, weight: 500)
                        .padding(.vertical, 6)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("show-all-categories")
            }
        }
        .onChange(of: selected, initial: true) { _, now in
            let first = Set(cats.prefix(Self.FEW).map(\.id))
            let beyond = now.subtracting(first)
            guard !beyond.isEmpty else { return }
            kept = several ? kept.union(beyond) : beyond
        }
    }

    /// The first few in rank. One chosen from beyond them takes the last place; where several
    /// can be chosen, they follow.
    static func few(_ cats: [RiyalEngine.Category], _ selected: Set<String>, _ kept: Set<String>,
                    several: Bool) -> [RiyalEngine.Category] {
        let first = Array(cats.prefix(FEW))
        let beyond = cats.dropFirst(FEW).filter { selected.contains($0.id) || kept.contains($0.id) }
        if several { return first + beyond }
        if let chosen = beyond.first(where: { selected.contains($0.id) }) { return Array(first.dropLast()) + [chosen] }
        guard let earlier = beyond.first, let last = first.last, !selected.contains(last.id) else { return first }
        return Array(first.dropLast()) + [earlier]
    }

    /// One category: its icon and name (two lines before it is cut, three at the largest
    /// text), the chosen one tinted, outlined and ticked.
    private func tile(_ c: RiyalEngine.Category) -> some View {
        let chosen = selected.contains(c.id)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        // It grows with the words, but not past what leaves "Groceries" whole on the SE.
        let iconSize = min(self.iconSize, 40)
        return Button { onTap(c.id) } label: {
            // Room for the tick between the icon and the name, at every text size.
            HStack(spacing: iconSize * 0.4) {
                CategoryIcon(categoryId: c.id, size: iconSize)
                    .overlay(alignment: .bottomTrailing) { if chosen { tick(iconSize) } }
                Text(verbatim: c.name)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .riyalFont(.subheadline)
            .foregroundStyle(colors.onSurface)
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(chosen ? colors.primaryContainer : colors.secondaryContainer, in: shape)
            .overlay { if chosen { shape.strokeBorder(colors.primary, lineWidth: 1.5) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("category-" + c.id)
    }

    /// The tick, on the icon's corner and past its edge, so it covers little of it.
    private func tick(_ iconSize: CGFloat) -> some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: iconSize * 0.6, weight: .bold))
            .symbolRenderingMode(.palette)
            .foregroundStyle(colors.onPrimary, colors.primary)
            .padding(.trailing, -iconSize * 0.3)
            .padding(.bottom, -iconSize * 0.25)
            .accessibilityHidden(true)
    }
}
