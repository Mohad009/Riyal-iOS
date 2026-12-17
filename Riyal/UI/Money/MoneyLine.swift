import RiyalEngine
import SwiftUI
import UIKit

/// `MoneyWriting`'s pieces as one `Text`: words as they are, each sign drawn to the font's
/// weight, `SIGN_EM` of its size tall, its middle on the middle of the text. Its own file,
/// with `SignShape.swift`, so the Home Screen widget compiles it too.
enum MoneyLine {
    static func text(_ pieces: [MoneyWriting.Piece], font: UIFont, scale: CGFloat) -> Text {
        let height = font.pointSize * MoneyWriting.SIGN_EM
        var out = Text(verbatim: "")
        for piece in pieces {
            switch piece {
            case .text(let words):
                out = out + Text(verbatim: words)
            case .sign(let code):
                if let image = SignArt.image(code: code, height: height, font: font, scale: scale) {
                    out = out + Text(Image(uiImage: image).renderingMode(.template))
                        .baselineOffset(SignArt.baselineOffset(height: image.size.height, font: font))
                } else {
                    out = out + Text(verbatim: Currencies.of(code)?.glyph ?? code)
                }
            }
        }
        return out
    }
}
