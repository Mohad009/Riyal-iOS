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
        guard let image = renderer.cgImage else { return (.zero, 0) }
        // Redrawn into a layout of our choosing (R, G, B, A bytes), whatever the
        // renderer's own is.
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let cg = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                     bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            cg.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return (.zero, 0) }
        let ink = stride(from: 3, to: bytes.count, by: 4).count(where: { bytes[$0] > 127 })
        return (CGSize(width: w, height: h), ink)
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
