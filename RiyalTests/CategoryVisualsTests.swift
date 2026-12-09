import RiyalEngine
import SwiftUI
import Testing
@testable import Riyal

/// Category badges and icons draw Android's art in the category's colours.
@MainActor
@Suite struct CategoryVisualsTests {

    /// How many pixels of `view` are not transparent.
    func inked(_ view: some View) -> (size: CGSize, ink: Int) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage, let data = image.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else { return (.zero, 0) }
        let alpha = image.bitmapInfo.rawValue & CGBitmapInfo.alphaInfoMask.rawValue
        let alphaFirst = alpha == CGImageAlphaInfo.premultipliedFirst.rawValue || alpha == CGImageAlphaInfo.first.rawValue
        var ink = 0
        for y in 0..<image.height {
            for x in 0..<image.width {
                let p = y * image.bytesPerRow + x * 4
                if bytes[alphaFirst ? p : p + 3] > 127 { ink += 1 }
            }
        }
        return (CGSize(width: image.width, height: image.height), ink)
    }

    @Test func aBadgeIsItsCircleWithTheIconOnIt() {
        let badge = inked(CategoryBadge(categoryId: "food").environment(\.riyal, .light))
        #expect(badge.size == CGSize(width: 44, height: 44))
        // A filled circle of 44: about π·22² pixels.
        #expect(abs(badge.ink - 1521) < 120)
    }

    @Test func anIconDrawsSomethingButNotItsWholeSquare() {
        for id in ["food", "salary", "gift", "other", "u_unknown"] {
            let icon = inked(CategoryIcon(categoryId: id, size: 48).environment(\.riyal, .dark))
            #expect(icon.size == CGSize(width: 48, height: 48), "\(id)")
            #expect(icon.ink > 48 * 48 / 10 && icon.ink < 48 * 48 * 9 / 10, "\(id): \(icon.ink)")
        }
    }

    @Test func badgeColoursComeFromTheEngine() {
        let food = Categories.colorFor("food")
        let (circle, icon) = Contrast.badgeColours(food, RiyalColors.light.card)
        let badge = RiyalColors.light.badge("food")
        #expect(badge.circle == Color(argb: circle))
        #expect(badge.icon == Color(argb: icon))
    }
}
