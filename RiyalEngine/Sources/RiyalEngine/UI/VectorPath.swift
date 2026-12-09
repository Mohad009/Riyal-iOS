import Foundation

/// An Android vector drawable's `pathData`, read into absolute drawing commands, so the
/// app draws the currency signs from the very path data Android draws (a SwiftUI `Shape`
/// replays the commands). Moves, lines, horizontals and verticals, cubic and quadratic
/// curves with their smooth forms, and close: everything the signs use. Arcs are not.
public struct VectorPath: Hashable, Sendable {

    public enum Command: Hashable, Sendable {
        case move(Double, Double)
        case line(Double, Double)
        case cubic(Double, Double, Double, Double, Double, Double)
        case quad(Double, Double, Double, Double)
        case close
    }

    public enum Problem: Error, Equatable {
        case unsupported(Character)
        case badNumber(at: Int)
    }

    public let viewportWidth: Double
    public let viewportHeight: Double
    public let commands: [Command]

    /// `data` in a `width` by `height` viewport, shifted by its group's translation.
    public init(_ data: String, width: Double, height: Double, translateX: Double = 0, translateY: Double = 0) throws {
        viewportWidth = width
        viewportHeight = height
        commands = try VectorPath.parse(data).map { c in
            switch c {
            case .move(let x, let y): return .move(x + translateX, y + translateY)
            case .line(let x, let y): return .line(x + translateX, y + translateY)
            case .cubic(let a, let b, let c, let d, let x, let y):
                return .cubic(a + translateX, b + translateY, c + translateX, d + translateY, x + translateX, y + translateY)
            case .quad(let a, let b, let x, let y): return .quad(a + translateX, b + translateY, x + translateX, y + translateY)
            case .close: return .close
            }
        }
    }

    /// The smallest box holding every point the path passes through or pulls towards.
    public var bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        var xs: [Double] = [], ys: [Double] = []
        for c in commands {
            switch c {
            case .move(let x, let y), .line(let x, let y): xs.append(x); ys.append(y)
            case .cubic(let a, let b, let c, let d, let x, let y): xs += [a, c, x]; ys += [b, d, y]
            case .quad(let a, let b, let x, let y): xs += [a, x]; ys += [b, y]
            case .close: break
            }
        }
        return (xs.min() ?? 0, ys.min() ?? 0, xs.max() ?? 0, ys.max() ?? 0)
    }

    static func parse(_ data: String) throws -> [Command] {
        let s = Array(data.utf8)
        var i = 0
        var out: [Command] = []
        var x = 0.0, y = 0.0, startX = 0.0, startY = 0.0
        // The last control point, for the smooth forms (S, T).
        var lastCubic: (Double, Double)?, lastQuad: (Double, Double)?
        var command: UInt8 = 0

        func skip() { while i < s.count, s[i] == 0x20 || s[i] == 0x2C || s[i] == 0x0A || s[i] == 0x0D || s[i] == 0x09 { i += 1 } }
        func number() throws -> Double {
            skip()
            let start = i
            if i < s.count, s[i] == 0x2B || s[i] == 0x2D { i += 1 }
            var dot = false, digits = false
            while i < s.count {
                let c = s[i]
                if c >= 0x30 && c <= 0x39 { digits = true; i += 1 }
                else if c == 0x2E && !dot { dot = true; i += 1 }
                else { break }
            }
            if i < s.count, s[i] == 0x65 || s[i] == 0x45, digits {
                i += 1
                if i < s.count, s[i] == 0x2B || s[i] == 0x2D { i += 1 }
                while i < s.count, s[i] >= 0x30 && s[i] <= 0x39 { i += 1 }
            }
            guard digits, let v = Double(String(decoding: s[start..<i], as: UTF8.self)) else { throw Problem.badNumber(at: start) }
            return v
        }
        while true {
            skip()
            guard i < s.count else { break }
            let c = s[i]
            if (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) {
                command = c
                i += 1
            } else if command == 0 {
                throw Problem.badNumber(at: i)
            }
            let relative = command >= 0x61
            let dx = relative ? x : 0, dy = relative ? y : 0
            switch command | 0x20 {
            case UInt8(ascii: "m"):
                x = try number() + dx; y = try number() + dy
                startX = x; startY = y
                out.append(.move(x, y))
                // Pairs after a move are lines.
                command = relative ? UInt8(ascii: "l") : UInt8(ascii: "L")
                lastCubic = nil; lastQuad = nil
            case UInt8(ascii: "l"):
                x = try number() + dx; y = try number() + dy
                out.append(.line(x, y)); lastCubic = nil; lastQuad = nil
            case UInt8(ascii: "h"):
                x = try number() + dx
                out.append(.line(x, y)); lastCubic = nil; lastQuad = nil
            case UInt8(ascii: "v"):
                y = try number() + dy
                out.append(.line(x, y)); lastCubic = nil; lastQuad = nil
            case UInt8(ascii: "c"):
                let x1 = try number() + dx, y1 = try number() + dy
                let x2 = try number() + dx, y2 = try number() + dy
                x = try number() + dx; y = try number() + dy
                out.append(.cubic(x1, y1, x2, y2, x, y)); lastCubic = (x2, y2); lastQuad = nil
            case UInt8(ascii: "s"):
                let (x1, y1) = lastCubic.map { (2 * x - $0.0, 2 * y - $0.1) } ?? (x, y)
                let x2 = try number() + dx, y2 = try number() + dy
                x = try number() + dx; y = try number() + dy
                out.append(.cubic(x1, y1, x2, y2, x, y)); lastCubic = (x2, y2); lastQuad = nil
            case UInt8(ascii: "q"):
                let x1 = try number() + dx, y1 = try number() + dy
                x = try number() + dx; y = try number() + dy
                out.append(.quad(x1, y1, x, y)); lastQuad = (x1, y1); lastCubic = nil
            case UInt8(ascii: "t"):
                let (x1, y1) = lastQuad.map { (2 * x - $0.0, 2 * y - $0.1) } ?? (x, y)
                x = try number() + dx; y = try number() + dy
                out.append(.quad(x1, y1, x, y)); lastQuad = (x1, y1); lastCubic = nil
            case UInt8(ascii: "z"):
                out.append(.close)
                x = startX; y = startY
                lastCubic = nil; lastQuad = nil
                command = 0
                continue
            default:
                throw Problem.unsupported(Character(UnicodeScalar(command)))
            }
            // Further numbers repeat the command (the loop's next turn); a letter starts another.
        }
        return out
    }
}
