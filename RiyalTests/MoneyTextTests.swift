import CoreGraphics
import RiyalEngine
import SwiftUI
import Testing
import UIKit
@testable import Riyal

/// The drawn currency signs on a real iOS runtime: they fit their box, and they are drawn
/// at the weight of the text beside them.
@Suite struct MoneyTextTests {

    /// How much of `image` is ink, 0 to 1.
    func ink(_ image: UIImage) -> Double {
        let cg = image.cgImage!
        let w = cg.width, h = cg.height
        // R, G, B, A bytes, a layout every CoreGraphics takes; ink is the alpha.
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        let inked = stride(from: 3, to: bytes.count, by: 4).count(where: { bytes[$0] > 127 })
        return Double(inked) / Double(w * h)
    }

    @Test func theRialSignFillsItsBoxAtItsAspect() throws {
        let font = RiyalFont.uiFont(size: 17, weight: 400)
        let image = try #require(SignArt.image(code: "OMR", height: 14, font: font, scale: 2))
        // Its aspect, to the nearest whole pixel at 2x.
        #expect(image.size.width == (14 * 1.7862 * 2).rounded() / 2)
        #expect(image.size.height == 14)
        #expect(image.size.width * 2 == (image.size.width * 2).rounded())
        #expect(image.renderingMode == .alwaysTemplate, "so it takes the text's colour")
        #expect(ink(image) > 0.1)
    }

    @Test func aWrittenCurrencyHasNoDrawing() {
        #expect(SignArt.image(code: "USD", height: 14, font: RiyalFont.uiFont(size: 17, weight: 400), scale: 2) == nil)
        #expect(SignShape(code: "USD") == nil)
        #expect(SignShape(code: "OMR") != nil)
    }

    @Test func strokesAreMeasuredAsPlausibleShares() {
        for (name, vector) in SignPaths.all {
            let stem = SignArt.signStem(name, vector)
            #expect(stem > 0.02 && stem < 0.3, "\(name): \(stem)")
        }
        let regular = SignArt.fontStem(RiyalFont.uiFont(size: 17, weight: 400))
        let bold = SignArt.fontStem(RiyalFont.uiFont(size: 17, weight: 700))
        #expect(regular > 0.04 && regular < 0.2, "\(regular)")
        #expect(bold > regular)
    }

    @Test func aSignBesideBoldTextCarriesMoreInkThanBesideLightText() throws {
        let light = try #require(SignArt.image(code: "OMR", height: 40, font: RiyalFont.uiFont(size: 50, weight: 200), scale: 2))
        let bold = try #require(SignArt.image(code: "OMR", height: 40, font: RiyalFont.uiFont(size: 50, weight: 800), scale: 2))
        #expect(ink(bold) > ink(light))
    }

    @Test func theShapeIsCentredInItsRect() {
        let shape = SignShape(code: "OMR")!
        let rect = CGRect(x: 10, y: 20, width: 100, height: 100)
        let box = shape.path(in: rect).boundingRect
        #expect(box.minX >= rect.minX - 0.5 && box.maxX <= rect.maxX + 0.5)
        #expect(box.minY >= rect.minY - 0.5 && box.maxY <= rect.maxY + 0.5)
        // Wider than tall: it spans most of the width, and is centred across it.
        #expect(box.width > 60)
        #expect(abs(box.midX - rect.midX) < 10)
    }

    @Test func aSignSitsOnTheMiddleOfTheText() {
        let font = RiyalFont.uiFont(size: 20, weight: 400)
        let h = 20 * MoneyWriting.SIGN_EM
        let offset = SignArt.baselineOffset(height: h, font: font)
        // Its middle, lifted off the baseline, is half way between ascender and descender.
        #expect(abs((offset + h / 2) - (font.ascender + font.descender) / 2) < 0.001)
    }
}
