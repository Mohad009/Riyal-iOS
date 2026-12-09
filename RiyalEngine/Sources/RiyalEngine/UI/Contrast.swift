import Foundation

/// WCAG contrast, in plain arithmetic so it can be tested off the device.
///
/// Colours here are 0xAARRGGBB as Android's `Int` (so `Categories.PALETTE` goes in as it
/// is), opaque. Text needs 4.5:1 against what it sits on; icons, bars and other graphics
/// that carry meaning need 3:1. Ported from Android's `ui/theme/Contrast.kt`, Float and
/// Double where it used them, so a colour comes out the same to the bit.
public enum Contrast {

    /// The contrast text needs against its background.
    public static let TEXT_CONTRAST = 4.5

    /// The contrast category colours are held to against the theme's cards: 3:1 is the
    /// floor for graphics, and the extra half keeps a thin bar or a small chip icon clear
    /// of it on the lighter surfaces too.
    public static let GRAPHIC_CONTRAST = 3.5

    /// How strongly a badge's circle is tinted with its category's colour.
    public static let BADGE_TINT: Float = 0.18

    /// Relative luminance, 0 for black to 1 for white.
    public static func luminance(_ argb: Int32) -> Double {
        func channel(_ c: UInt32) -> Double {
            let v = Double(c) / 255.0
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let u = UInt32(bitPattern: argb)
        return 0.2126 * channel((u >> 16) & 0xFF) + 0.7152 * channel((u >> 8) & 0xFF) + 0.0722 * channel(u & 0xFF)
    }

    /// The WCAG contrast ratio of two opaque colours, 1 to 21.
    public static func contrast(_ a: Int32, _ b: Int32) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// `color` with its lightness moved - its hue and saturation kept - just far enough to
    /// stand `ratio`:1 against `background`: darker on a light background, lighter on a
    /// dark one. A colour that already stands out is returned as it is.
    public static func legibleOn(_ color: Int32, _ background: Int32, _ ratio: Double) -> Int32 {
        if contrast(color, background) >= ratio { return color }
        var hsl = toHsl(color)
        let darken = luminance(background) > 0.5
        var shifted = color
        for _ in 1...100 {
            hsl[2] = min(max(hsl[2] + (darken ? -0.01 : 0.01), 0), 1)
            shifted = fromHsl(hsl, alpha: UInt32(bitPattern: color) >> 24)
            if contrast(shifted, background) >= ratio { return shifted }
        }
        return shifted
    }

    /// `color` laid at `alpha` over the opaque `background`.
    public static func blend(_ color: Int32, _ alpha: Float, _ background: Int32) -> Int32 {
        let c = UInt32(bitPattern: color), bg = UInt32(bitPattern: background)
        func mix(_ shift: UInt32) -> UInt32 {
            // Kotlin's round(Float): ties to even.
            let v = Float((c >> shift) & 0xFF) * alpha + Float((bg >> shift) & 0xFF) * (1 - alpha)
            return UInt32(v.rounded(.toNearestOrEven))
        }
        return Int32(bitPattern: 0xFF00_0000 | (mix(16) << 16) | (mix(8) << 8) | mix(0))
    }

    /// A category badge on `card`: its circle, `color` faintly over the card, and the icon
    /// colour that reads on that circle. The circle is a shade off the card, so the icon is
    /// fitted to the circle itself rather than to the card.
    public static func badgeColours(_ color: Int32, _ card: Int32, alpha: Float = BADGE_TINT) -> (circle: Int32, icon: Int32) {
        let shown = legibleOn(color, card, GRAPHIC_CONTRAST)
        let circle = blend(shown, alpha, card)
        return (circle, legibleOn(shown, circle, 3.0))
    }

    /// Black or white, whichever reads better on `fill`: for an icon or tick drawn on it.
    public static func inkOn(_ fill: Int32) -> Int32 {
        let white = Int32(bitPattern: 0xFFFF_FFFF), black = Int32(bitPattern: 0xFF00_0000)
        return contrast(white, fill) >= contrast(black, fill) ? white : black
    }

    private static func toHsl(_ argb: Int32) -> [Float] {
        let u = UInt32(bitPattern: argb)
        let r = Float((u >> 16) & 0xFF) / 255, g = Float((u >> 8) & 0xFF) / 255, b = Float(u & 0xFF) / 255
        let hi = max(r, max(g, b)), lo = min(r, min(g, b))
        let l = (hi + lo) / 2
        let d = hi - lo
        if d == 0 { return [0, 0, l] }
        let s = d / (1 - abs(2 * l - 1))
        let h: Float
        if hi == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
        else if hi == g { h = 60 * ((b - r) / d + 2) }
        else { h = 60 * ((r - g) / d + 4) }
        return [(h + 360).truncatingRemainder(dividingBy: 360), min(max(s, 0), 1), l]
    }

    private static func fromHsl(_ hsl: [Float], alpha: UInt32) -> Int32 {
        let h = hsl[0], s = hsl[1], l = hsl[2]
        let c = (1 - abs(2 * l - 1)) * s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = l - c / 2
        let (r, g, b): (Float, Float, Float) =
            h < 60 ? (c, x, 0) : h < 120 ? (x, c, 0) : h < 180 ? (0, c, x) :
            h < 240 ? (0, x, c) : h < 300 ? (x, 0, c) : (c, 0, x)
        func byte(_ v: Float) -> UInt32 { UInt32(min(max(Int(((v + m) * 255).rounded(.toNearestOrEven)), 0), 255)) }
        return Int32(bitPattern: (alpha << 24) | (byte(r) << 16) | (byte(g) << 8) | byte(b))
    }
}
