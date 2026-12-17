import RiyalEngine
import SwiftUI

/// A category's icon, Android's own Material Symbols art (`CategoryIcons` in the engine),
/// each of its paths filled in `color`. Arrows and the receipt turn round in Arabic, as
/// Android's `autoMirrored` icons do.
struct CategoryGlyph: View {
    let art: CategoryArt
    var color: Color

    @Environment(\.layoutDirection) private var direction

    init(categoryId: String, color: Color) {
        art = CategoryIcons.artFor(categoryId)
        self.color = color
    }

    init(iconKey: String, color: Color) {
        art = CategoryIcons.artByKey(iconKey)
        self.color = color
    }

    var body: some View {
        ZStack {
            ForEach(art.layers.indices, id: \.self) { i in
                SignShape(art.layers[i]).fill(color)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .drawnAsIs()
        // Turned round only where Android's icon is `autoMirrored`.
        .scaleEffect(x: art.mirrored && direction == .rightToLeft ? -1 : 1, y: 1)
        .accessibilityHidden(true)
    }
}

extension RiyalColors {
    /// A category's colour as this theme can show it: its own, shifted just enough to
    /// stand out on the cards. Android's `categoryColor`; never the raw palette, which falls
    /// under 3:1 on light cards.
    func category(_ id: String) -> Color {
        legible(argb: Categories.colorFor(id))
    }

    /// A badge's circle and icon colours for a category, on this theme's cards.
    func badge(_ id: String) -> (circle: Color, icon: Color) {
        let (circle, icon) = Contrast.badgeColours(Categories.colorFor(id), card)
        return (Color(argb: circle), Color(argb: icon))
    }
}

/// The category's icon on a circle of its own colour: the badge at the head of a row.
/// Android's `CategoryBadge`.
struct CategoryBadge: View {
    let categoryId: String
    var size: CGFloat = 44

    @Environment(\.riyal) private var colors

    var body: some View {
        let (circle, ink) = colors.badge(categoryId)
        CategoryGlyph(categoryId: categoryId, color: ink)
            .frame(width: size / 2, height: size / 2)
            .frame(width: size, height: size)
            .background(circle, in: .circle)
    }
}

/// A small category icon for chips and inline rows, in the category's colour. Android's
/// `CategoryIcon`.
struct CategoryIcon: View {
    let categoryId: String
    var size: CGFloat = 18

    @Environment(\.riyal) private var colors

    var body: some View {
        CategoryGlyph(categoryId: categoryId, color: colors.category(categoryId))
            .frame(width: size, height: size)
    }
}
