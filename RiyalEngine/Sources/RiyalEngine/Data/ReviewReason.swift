import Foundation

/// One step of a parse's trace: a string key (Android's `R.string` name) and its
/// arguments. Port of `ParseNote`.
public struct ParseNote: Hashable, Sendable {
    public enum Arg: Hashable, Sendable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral {
        case text(String)
        case int(Int)
        case note(ParseNote)

        public init(stringLiteral value: String) { self = .text(value) }
        public init(integerLiteral value: Int) { self = .int(value) }
    }

    public let id: String
    public let args: [Arg]

    public init(_ id: String, _ args: [Arg] = []) {
        self.id = id
        self.args = args
    }

    /// The note in the app's language, through the log's attached strings.
    public func text(_ log: VerboseLog = Verbose.shared) -> String {
        let resolved: [CVarArg] = args.map { arg -> CVarArg in
            switch arg {
            case .text(let s): return s
            case .int(let n): return n
            case .note(let n): return n.text(log)
            }
        }
        return log.str(id, resolved)
    }
}

/// Port of `data/ReviewReason.kt`: why a message waits in Review, as a stored code.
public enum ReviewReason {
    public static let SEPARATOR = "|"
    public static let NO_AMOUNT = "no_amount"
    public static let BALANCE_ONLY = "balance_only"
    public static let AMOUNT_UNPARSABLE = "amount_unparsable"
    public static let AMOUNT_ZERO = "amount_zero"
    public static let DIRECTION_UNKNOWN = "direction_unknown"

    public static func noteOf(_ code: String) -> ParseNote? {
        let arg = code.kSubstringAfter(SEPARATOR, "")
        let id: String
        switch code.kSubstringBefore(SEPARATOR) {
        case NO_AMOUNT: id = "reason_no_amount"
        case BALANCE_ONLY: id = "reason_balance_only"
        case AMOUNT_UNPARSABLE: id = "reason_amount_unparsable"
        case AMOUNT_ZERO: id = "reason_amount_zero"
        case DIRECTION_UNKNOWN: id = "reason_direction_unknown"
        default: return nil
        }
        return ParseNote(id, arg.isEmpty ? [] : [.text(arg)])
    }

    public static func reasonText(_ code: String, _ log: VerboseLog = Verbose.shared) -> String {
        noteOf(code)?.text(log) ?? code
    }
}
