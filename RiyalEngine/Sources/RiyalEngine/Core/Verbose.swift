import Foundation

/// One line of the activity log. Port of `LogLine`.
public struct LogLine: Hashable, Sendable {
    public enum Kind: String, Sendable { case INFO, OK, SKIP, FAIL, SCAN }

    public let atMillis: Int64
    public let kind: Kind
    public let text: String

    /// Formatted only when something shows it: a full scan writes tens of thousands of
    /// lines nobody watches.
    public var time: String {
        Dates.pattern("h:mm:ss a").string(from: Date(timeIntervalSince1970: Double(atMillis) / 1000))
    }
}

/// Where the log's words come from: the app's string tables (English or Arabic). The
/// engine has no strings of its own; with none attached, a keyed line is empty, as on
/// Android before `attach`.
public protocol VerboseStrings: Sendable {
    /// The string for an Android-style key (`scanlog_proven`), formatted with `args`.
    func string(_ key: String, _ args: [CVarArg]) -> String
    /// The plural for a key, for count `n`, with `n` in it.
    func plural(_ key: String, _ n: Int) -> String
}

/// The in-app activity log: every step taken while touching messages, so the user can
/// see exactly what was read, parsed, skipped or refused. In memory only; never written
/// to disk, never leaves the device. Port of `core/Verbose.kt`.
///
/// `Verbose.shared` is what the engine writes to (Android's `object Verbose`); tests make
/// their own.
public final class VerboseLog: @unchecked Sendable {
    public static let maxLines = 4000
    static let flushEvery = 16

    private let lock = NSLock()
    private var buffer: [LogLine] = []
    private var head = 0 // index of the oldest line once the ring is full
    private var pendingSinceFlush = 0
    private var published: [LogLine] = []
    private var observer: (@Sendable ([LogLine]) -> Void)?
    private var strings: (any VerboseStrings)?

    public init() {}

    /// Called with the lines every few writes while set (the log screen is open). The
    /// buffer is filled either way, so the record is complete when someone opens it.
    public func observe(_ observer: (@Sendable ([LogLine]) -> Void)?) {
        lock.lock()
        self.observer = observer
        lock.unlock()
    }

    public func attach(_ strings: (any VerboseStrings)?) {
        lock.lock()
        self.strings = strings
        lock.unlock()
    }

    public func log(_ kind: LogLine.Kind, _ text: String) {
        let line = LogLine(atMillis: Int64((Date().timeIntervalSince1970 * 1000).rounded()), kind: kind, text: text)
        lock.lock()
        if buffer.count < Self.maxLines {
            buffer.append(line)
        } else {
            buffer[head] = line
            head = (head + 1) % Self.maxLines
        }
        pendingSinceFlush += 1
        var toSend: [LogLine]?
        if pendingSinceFlush >= Self.flushEvery, observer != nil { toSend = flushLocked() }
        let observer = self.observer
        lock.unlock()
        if let toSend { observer?(toSend) }
    }

    public func info(_ text: String) { log(.INFO, text) }
    public func ok(_ text: String) { log(.OK, text) }
    public func skip(_ text: String) { log(.SKIP, text) }
    public func fail(_ text: String) { log(.FAIL, text) }
    public func scan(_ text: String) { log(.SCAN, text) }

    public func str(_ key: String, _ args: CVarArg...) -> String { str(key, args) }

    public func str(_ key: String, _ args: [CVarArg]) -> String {
        lock.lock()
        let strings = self.strings
        lock.unlock()
        return strings?.string(key, args) ?? ""
    }

    public func count(_ key: String, _ n: Int) -> String {
        lock.lock()
        let strings = self.strings
        lock.unlock()
        return strings?.plural(key, n) ?? ""
    }

    public func info(key: String, _ args: CVarArg...) { info(str(key, args)) }
    public func ok(key: String, _ args: CVarArg...) { ok(str(key, args)) }
    public func skip(key: String, _ args: CVarArg...) { skip(str(key, args)) }
    public func fail(key: String, _ args: CVarArg...) { fail(str(key, args)) }
    public func scan(key: String, _ args: CVarArg...) { scan(str(key, args)) }

    /// The lines as last published.
    public var lines: [LogLine] {
        lock.lock()
        defer { lock.unlock() }
        return published
    }

    public func flush() {
        lock.lock()
        let out = flushLocked()
        let observer = self.observer
        lock.unlock()
        observer?(out)
    }

    public func clear() {
        lock.lock()
        buffer.removeAll()
        head = 0
        let out = flushLocked()
        let observer = self.observer
        lock.unlock()
        observer?(out)
    }

    public func dump() -> String {
        lock.lock()
        let all = orderedLocked()
        lock.unlock()
        return all.map { "[\($0.time)] \($0.kind.rawValue) \($0.text)" }.joined(separator: "\n")
    }

    private func orderedLocked() -> [LogLine] {
        Array(buffer[head...] + buffer[..<head])
    }

    private func flushLocked() -> [LogLine] {
        pendingSinceFlush = 0
        published = orderedLocked()
        return published
    }
}

/// The engine's log, as Android's `Verbose` object.
public enum Verbose {
    public static let shared = VerboseLog()
}
