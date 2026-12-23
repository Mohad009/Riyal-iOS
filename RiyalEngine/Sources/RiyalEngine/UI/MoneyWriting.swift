import Foundation

/// Which sign an amount carries in front of it.
///
/// Money out and money in are said with a sign on every row; a balance or a net figure
/// only shows one when it is actually below zero.
public enum MoneySign: Sendable {
    case NONE, NEGATIVE, OUT, IN

    public func prefix(_ minor: Int64) -> String {
        switch self {
        case .NONE: return ""
        case .NEGATIVE: return minor < 0 ? MoneyWriting.MINUS : ""
        case .OUT: return MoneyWriting.MINUS
        case .IN: return "+"
        }
    }
}

/// How an amount is written: the figure with the currency's own sign (the rial sign for
/// rials) rather than its code. Android's `appendAmount` and `withCurrencySigns`
/// (`MoneyText.kt`), as pieces of text and signs: the app turns a `.sign` into the drawn
/// sign set into the line.
///
/// The figure and its plus or minus sit in a left-to-right isolate, so "−12.500" reads the
/// same way round in Arabic. A sign that follows the figure, as the Gulf signs do, sits
/// outside that isolate: in English it lands to the right of the number and in Arabic to
/// the left, which is where each script puts it. A leading sign ("$9.99") is part of the
/// figure in both.
public enum MoneyWriting {

    /// Height of a drawn sign set into a line, as a share of the font size.
    public static let SIGN_EM = 0.78

    public static let LRI = "\u{2066}"
    public static let RLI = "\u{2067}"
    public static let PDI = "\u{2069}"
    public static let NARROW_SPACE = "\u{202F}"
    public static let MINUS = "\u{2212}"

    public enum Piece: Hashable, Sendable {
        case text(String)
        /// The drawn sign of this currency code (one with `CurrencyInfo.symbol`).
        case sign(String)
    }

    /// `minor` in `currency`, signed as `sign` asks.
    public static func amount(_ minor: Int64, _ currency: String, sign: MoneySign = .NEGATIVE) -> [Piece] {
        pieces(prefix: sign.prefix(minor), number: Money.formatAmount(Int64(clamping: minor.magnitude), currency), code: currency)
    }

    /// What a screen reader says for the amount: the figure and the code.
    public static func spoken(_ minor: Int64, _ currency: String, sign: MoneySign = .NEGATIVE) -> String {
        "\(sign.prefix(minor))\(Money.formatAmount(Int64(clamping: minor.magnitude), currency)) \(currency)"
    }

    public static func pieces(prefix: String, number: String, code: String) -> [Piece] {
        guard let info = Currencies.of(code) else {
            return [.text(LRI + prefix + code + " " + number + PDI)]
        }
        let sign: Piece = info.symbol != nil ? .sign(code) : .text(info.glyph)
        if info.symbolAfter {
            return merged([.text(LRI + prefix + number + PDI + NARROW_SPACE), sign])
        }
        // "$9.99" reads as one thing; "Rs1,200" does not.
        let gap = info.symbol == nil && (info.glyph.last?.isLetter ?? false) ? " " : ""
        return merged([.text(LRI + prefix), sign, .text(gap + number + PDI)])
    }

    /// "OMR 12.500", maybe isolated and signed, as `Money.format` and the screens'
    /// sentences write it.
    static let WRITTEN_AMOUNT = JRegex("\u{2066}?([\u{2212}+\\-] ?)?([A-Z]{3}) (\\d[\\d,]*(?:\\.\\d+)?)\u{2069}?")

    /// `text` with every written amount of a known currency turned into a figure and its
    /// sign, and the codes whose signs it needs.
    ///
    /// `rightToLeft`: the screen reads that way. iOS isolates what is put into an Arabic
    /// sentence, and an isolate with no letter in it (a figure and a drawn sign) reads left
    /// to right, so the sign landed right of the figure there and left of it everywhere
    /// else. The amount then says its own direction, whatever stands round it.
    public static func sentence(_ text: String, rightToLeft: Bool = false) -> [Piece] {
        var out: [Piece] = []
        var last = 0
        for m in WRITTEN_AMOUNT.findAll(text) {
            let code = m.groupValues[2]
            guard let info = Currencies.of(code) else { continue }
            // Only take the isolate marks when both ends of one were matched: half a pair
            // left behind would throw the rest of the line out of order.
            let opened = m.value.unicodeScalars.first == "\u{2066}"
            let closed = m.value.unicodeScalars.last == "\u{2069}"
            let start = opened && !closed ? m.first + 1 : m.first
            let end = closed && !opened ? m.last : m.last + 1
            out.append(.text(text.k(last, start)))
            let turned = rightToLeft && info.symbolAfter
            if turned { out.append(.text(RLI)) }
            out += pieces(prefix: m.groupValues[1].kTrim, number: m.groupValues[3], code: code)
            if turned { out.append(.text(PDI)) }
            last = end
        }
        out.append(.text(text.k(from: last)))
        return merged(out)
    }

    /// Neighbouring texts joined and empty ones dropped.
    static func merged(_ pieces: [Piece]) -> [Piece] {
        var out: [Piece] = []
        for p in pieces {
            if case .text(let t) = p {
                if t.isEmpty { continue }
                if case .text(let before)? = out.last {
                    out[out.count - 1] = .text(before + t)
                    continue
                }
            }
            out.append(p)
        }
        return out
    }
}
