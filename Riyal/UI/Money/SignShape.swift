import CoreGraphics
import RiyalEngine
import SwiftUI
import UIKit

/// A currency sign drawn from Android's own path data (`SignPaths`), fitted into its rect
/// and centred, as Android's `SignGlyph` fits a vector's viewport.
struct SignShape: Shape {
    let vector: VectorPath

    init(_ vector: VectorPath) {
        self.vector = vector
    }

    /// The drawn sign of `code`, or nil for a currency that is written (`$`, `QR`).
    init?(code: String) {
        guard let name = Currencies.of(code)?.symbol, let vector = SignPaths.all[name] else { return nil }
        self.vector = vector
    }

    func path(in rect: CGRect) -> Path {
        Path(SignShape.cgPath(vector, fitting: rect))
    }

    /// The scale that fits the viewport into `size`.
    static func scale(_ vector: VectorPath, in size: CGSize) -> CGFloat {
        min(size.width / vector.viewportWidth, size.height / vector.viewportHeight)
    }

    /// The path in viewport units, then scaled and centred into `rect`.
    static func cgPath(_ vector: VectorPath, fitting rect: CGRect) -> CGPath {
        let s = scale(vector, in: rect.size)
        var t = CGAffineTransform(translationX: rect.minX + (rect.width - vector.viewportWidth * s) / 2,
                                  y: rect.minY + (rect.height - vector.viewportHeight * s) / 2)
            .scaledBy(x: s, y: s)
        return cgPath(vector).copy(using: &t) ?? cgPath(vector)
    }

    static func cgPath(_ vector: VectorPath) -> CGPath {
        let p = CGMutablePath()
        for c in vector.commands {
            switch c {
            case .move(let x, let y): p.move(to: CGPoint(x: x, y: y))
            case .line(let x, let y): p.addLine(to: CGPoint(x: x, y: y))
            case .cubic(let x1, let y1, let x2, let y2, let x, let y):
                p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
            case .quad(let x1, let y1, let x, let y):
                p.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x1, y: y1))
            case .close: p.closeSubpath()
            }
        }
        return p
    }
}

/// Currency signs drawn at the weight of the text beside them, as images a `Text` can hold.
///
/// The signs are filled outlines cut for one weight, and the text beside them comes in
/// every weight from a caption to a headline. So both are measured, as Android's
/// `SignGlyph` measures them: the font's stroke (the stem of an "I", as a share of its
/// size) and the sign's (twice its area over its outline, as a share of its height). The
/// sign is then thickened or thinned by the difference, never by more than half its own
/// stroke.
enum SignArt {

    private static let images = NSCache<NSString, UIImage>()
    private static let lock = NSLock()
    private static var signStems: [String: CGFloat] = [:]
    private static var fontStems: [String: CGFloat] = [:]

    /// `code`'s sign, `height` points tall, at the weight of `font`; a template image, so
    /// it takes the text's colour. Nil for a currency that has no drawn sign.
    static func image(code: String, height: CGFloat, font: UIFont, scale: CGFloat) -> UIImage? {
        guard let info = Currencies.of(code), let name = info.symbol, let vector = SignPaths.all[name] else { return nil }
        let key = "\(code)|\(height)|\(fontKey(font))|\(scale)" as NSString
        if let image = images.object(forKey: key) { return image }

        // Whole pixels: the renderer rounds a size up, which would leave a sliver of blank
        // after the sign.
        let k = max(scale, 1)
        let px = { (v: CGFloat) in max(1, (v * k).rounded()) / k }
        let size = CGSize(width: px(height * CGFloat(info.symbolAspect)), height: px(height))
        let s = SignShape.scale(vector, in: size)
        let signStroke = signStem(name, vector) * vector.viewportHeight * s
        let fontStroke = fontStem(font) * font.pointSize
        let change = min(max(fontStroke - signStroke, -signStroke * 0.5), signStroke * 0.5)

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.setFillColor(UIColor.black.cgColor)
            cg.setStrokeColor(UIColor.black.cgColor)
            cg.setLineJoin(.round)
            let path = SignShape.cgPath(vector, fitting: CGRect(origin: .zero, size: size))
            cg.addPath(path)
            cg.fillPath()
            if change != 0 {
                // A stroke on the outline adds half its width each side: the stroke grows
                // (or, cut away, shrinks) by exactly `change`.
                if change < 0 { cg.setBlendMode(.clear) }
                cg.setLineWidth(abs(change))
                cg.addPath(path)
                cg.strokePath()
            }
        }.withRenderingMode(.alwaysTemplate)
        images.setObject(image, forKey: key)
        return image
    }

    /// How far to lift a sign of `height` off the baseline so its middle sits on the
    /// middle of the text (Android's `PlaceholderVerticalAlign.TextCenter`).
    static func baselineOffset(height: CGFloat, font: UIFont) -> CGFloat {
        (font.ascender + font.descender) / 2 - height / 2
    }

    private static func fontKey(_ font: UIFont) -> String {
        let variation = (CTFontCopyVariation(font as CTFont) as? [NSNumber: NSNumber]) ?? [:]
        return "\(font.fontName)|\(variation.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ","))"
    }

    /// The sign's typical stroke as a share of its viewport height. A shape made of strokes
    /// has an area of about thickness × length and an outline of about twice the length, so
    /// twice the area over the outline is the thickness, measured on a raster.
    static func signStem(_ name: String, _ vector: VectorPath) -> CGFloat {
        lock.lock()
        defer { lock.unlock() }
        if let stem = signStems[name] { return stem }
        let px = 240
        let s = CGFloat(px) / vector.viewportHeight
        let width = max(1, Int(vector.viewportWidth * s))
        let stem = raster(width: width, height: px, draw: { cg in
            cg.scaleBy(x: s, y: s)
            cg.addPath(SignShape.cgPath(vector))
            cg.fillPath()
        }) { on in
            var area = 0, edge = 0
            for y in 0..<px {
                for x in 0..<width where on(x, y) {
                    area += 1
                    if !on(x - 1, y) || !on(x + 1, y) || !on(x, y - 1) || !on(x, y + 1) { edge += 1 }
                }
            }
            return edge == 0 ? 0.1 : 2 * CGFloat(area) / CGFloat(edge) / CGFloat(px)
        }
        signStems[name] = stem
        return stem
    }

    /// The stem of `font`'s "I", as a share of its size.
    static func fontStem(_ font: UIFont) -> CGFloat {
        let key = fontKey(font)
        lock.lock()
        defer { lock.unlock() }
        if let stem = fontStems[key] { return stem }
        let probe = font.withSize(100)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "I", attributes: [
            .font: probe,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]))
        let width = max(1, Int(ceil(CTLineGetTypographicBounds(line, nil, nil, nil))) + 2)
        let descent = Int(ceil(-probe.descender))
        let height = max(1, Int(ceil(probe.ascender)) + descent)
        // Half way up the capital (35 above the baseline at 100 pt): clear of any serif.
        let row = min(height - 1, descent + 35)
        let stem = raster(width: width, height: height, draw: { cg in
            cg.textPosition = CGPoint(x: 1, y: CGFloat(descent))
            CTLineDraw(line, cg)
        }) { on in
            var run = 0, longest = 0
            for x in 0..<width {
                run = on(x, row) ? run + 1 : 0
                longest = max(longest, run)
            }
            return longest == 0 ? 0.09 : CGFloat(longest) / 100
        }
        fontStems[key] = stem
        return stem
    }

    /// Draws white on black into a grey bitmap (y up, as CoreGraphics draws) and measures it
    /// with `on(x, y)`: whether that pixel is more than half covered; outside is never on.
    /// Plain 8-bit grey is a format every CoreGraphics takes.
    private static func raster(width: Int, height: Int, draw: (CGContext) -> Void,
                               measure: (_ on: (Int, Int) -> Bool) -> CGFloat) -> CGFloat {
        guard let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue),
              let data = cg.data
        else { return 0.1 }
        cg.setFillColor(gray: 0, alpha: 1)
        cg.fill(CGRect(x: 0, y: 0, width: width, height: height))
        cg.setFillColor(gray: 1, alpha: 1)
        draw(cg)
        let bytes = data.bindMemory(to: UInt8.self, capacity: cg.bytesPerRow * height)
        let stride = cg.bytesPerRow
        // Memory holds the top row first; y counts up from the bottom.
        return measure { x, y in
            x >= 0 && x < width && y >= 0 && y < height && bytes[(height - 1 - y) * stride + x] > 127
        }
    }
}

extension View {
    /// Drawn art as it was drawn, in either language. SwiftUI mirrors a shape's path in a
    /// right-to-left layout, which turned the rial sign and the category icons round in
    /// Arabic; a sign never turns round, and an icon only where it is meant to.
    func drawnAsIs() -> some View {
        environment(\.layoutDirection, .leftToRight)
    }
}
