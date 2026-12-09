import Testing
import Foundation
@testable import RiyalEngine

/// The parity corpus: Android's own engine read `Parity/messages.txt` (made-up messages)
/// and wrote down what it made of them in `Parity/expected.json` (tools/parity/run.sh).
/// The port must make the same of every one: how each message reads, read either way, its
/// kind, its category, which balance line it is on, which kinds are proven, which accounts
/// the inbox founds and where each record goes.
///
/// The output is written here exactly as Corpus.kt writes it, and compared as parsed JSON,
/// one message and one field at a time, so a failure names what differs.
@Suite struct ParityTests {

    static let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Parity")
    static let BASE: Int64 = 1_800_000_000_000

    struct Msg { let id: String; let sender: String; let at: Int64; let body: String }

    static func messages() throws -> [Msg] {
        let text = try String(contentsOf: dir.appendingPathComponent("messages.txt"), encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            .filter { !$0.kIsBlank && !$0.hasPrefix("#") }
            .enumerated().map { i, line in
                let parts = line.components(separatedBy: "@@")
                let body = parts.dropFirst(2).joined(separator: "@@").replacingOccurrences(of: "\\n", with: "\n")
                return Msg(id: "m\(i)", sender: parts[0], at: BASE + Int64(parts[1])! * 3_600_000, body: body)
            }
    }

    static func expected() throws -> [String: Any] {
        let data = try Data(contentsOf: dir.appendingPathComponent("expected.json"))
        return try JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    // ── written as Corpus.kt writes it ──

    func q(_ s: String?) -> String {
        guard let s else { return "null" }
        var out = ""
        JSONValue.quote(s, into: &out)
        return out
    }
    func arr(_ items: [String]) -> String { "[" + items.joined(separator: ",") + "]" }
    func obj(_ pairs: [(String, String)]) -> String { "{" + pairs.map { q($0.0) + ":" + $0.1 }.joined(separator: ",") + "}" }
    func num<T>(_ v: T?) -> String { v.map { "\($0)" } ?? "null" }

    func note(_ n: ParseNote) -> String {
        obj([("id", q(n.id)), ("args", arr(n.args.map { a in
            switch a {
            case .note(let inner): return note(inner)
            case .text(let s): return q(s)
            case .int(let i): return q(String(i))
            }
        }))])
    }

    func parsed(_ p: SmsParser.Parsed?) -> String {
        guard let p else { return "null" }
        return obj([
            ("amount", num(p.amountMinor)), ("currency", q(p.currency)), ("direction", q(p.direction.rawValue)),
            ("merchant", q(p.merchant)), ("confidence", num(p.confidence)), ("trace", arr(p.trace.map(note))),
            ("balance", num(p.balanceMinor)), ("balanceCurrency", q(p.balanceCurrency)), ("tail", q(p.accountTail)),
            ("tailIsCard", "\(p.tailIsCard)"), ("head", q(p.accountHead)),
            ("groups", p.accountGroups.map { arr($0.map(q)) } ?? "null"),
            ("transferHint", "\(p.transferHint)"), ("selfTransferTo", q(p.selfTransferTo)), ("bankStamp", q(p.bankStamp)),
        ])
    }

    func result(_ r: SmsParser.Result) -> String {
        switch r {
        case .parsed(let p): return obj([("kind", q("parsed")), ("parsed", parsed(p))])
        case .needsReview(let r):
            return obj([("kind", q("review")), ("reason", q(r.reason)), ("trace", arr(r.trace.map(note))),
                        ("amount", num(r.amountMinor)), ("currency", q(r.currency)), ("merchant", q(r.merchant)),
                        ("words", arr(r.suggestedWords.map(q)))])
        case .skipped(let n): return obj([("kind", q("skipped")), ("note", note(n))])
        }
    }

    /// The Swift engine over the corpus, as the JSON Corpus.kt writes.
    func run(_ messages: [Msg]) -> [String: Any] {
        let parser = SmsParser(expenseKeywords: Prefs.DEFAULT_EXPENSE_KEYWORDS, incomeKeywords: Prefs.DEFAULT_INCOME_KEYWORDS,
                               defaultCurrency: "OMR")
        let results = messages.map { parser.parse($0.body) }
        let facts: [SmsParser.Parsed?] = messages.indices.map { i in
            switch results[i] {
            case .parsed(let p): return p
            case .needsReview(let r): return r.amountMinor != nil ? parser.parseAs(messages[i].body, .EXPENSE) : nil
            case .skipped: return nil
            }
        }
        let perMessage = messages.indices.map { i -> String in
            let m = messages[i]
            let cat = results[i].parsed.map { Categorizer.categorize($0.direction, $0.merchant, m.body, [], sender: m.sender) }
            return obj([
                ("id", q(m.id)), ("skeleton", q(Skeleton.of(m.sender, m.body))),
                ("choices", arr(parser.amountChoices(m.body).map { c in
                    arr([q(c.raw), q(c.currency), num(c.minor), "\(c.nearBalance)"])
                })),
                ("result", result(results[i])),
                ("asOut", parsed(parser.parseAs(m.body, .EXPENSE))),
                ("asIn", parsed(parser.parseAs(m.body, .INCOME))),
                ("reversal", parsed(parser.reversalOf(m.body))),
                ("category", cat.map { arr([q($0.categoryId), q($0.pattern), note($0.source)]) } ?? "null"),
            ])
        }

        let points = messages.indices.compactMap { i -> BalanceChain.Point? in
            guard let f = facts[i] else { return nil }
            return ScanEngine.pointOf(messages[i].id, messages[i].sender, messages[i].at, f)
        }
        let chains = BalanceChain.chain(points)
        var lineNames: [Int: Int] = [:]
        for m in messages { if let l = chains.lineOf[m.id], lineNames[l] == nil { lineNames[l] = lineNames.count } }

        let sightings = messages.indices.map { i in
            let m = messages[i], p = results[i].parsed
            return TemplateInference.Observation(key: Skeleton.of(m.sender, m.body), sender: m.sender, messageId: m.id,
                                                 atMillis: m.at, body: m.body, read: p?.direction, proven: chains.directions[m.id],
                                                 selfTransfer: p?.selfTransferTo != nil, skipped: results[i].skipped != nil,
                                                 hasAmount: facts[i] != nil)
        }
        let templates = TemplateInference.infer(sightings)

        let parsedIdx = messages.indices.filter { results[$0].parsed != nil }
        let observations = AccountDiscovery.resolveMaskedTails(parsedIdx.map { i in
            let m = messages[i], f = results[i].parsed!
            return AccountDiscovery.Observation(m.sender, f.accountTail, f.balanceCurrency ?? f.currency, f.balanceMinor, m.at,
                                                f.direction == .EXPENSE ? -f.amountMinor : f.amountMinor,
                                                tailIsCard: f.tailIsCard, line: chains.lineOf[m.id], accountId: nil,
                                                head: f.tailIsCard ? nil : f.accountHead, groups: f.tailIsCard ? nil : f.accountGroups)
        })
        let accounts = AccountDiscovery.propose(observations)
        let lineAccounts = AccountDiscovery.lineAccounts(accounts, observations)
        let routes = parsedIdx.enumerated().map { k, i -> String in
            let m = messages[i], f = results[i].parsed!
            let tail = observations[k].accountTail ?? f.accountTail
            let id = (f.tailIsCard ? nil : tail.flatMap { AccountDiscovery.ownerOf(accounts, m.sender, $0) })
                ?? chains.lineOf[m.id].flatMap { lineAccounts[$0] }
                ?? AccountDiscovery.routeTo(accounts, m.sender, tail, tailIsCard: f.tailIsCard)
            return q(m.id) + ":" + obj([("tail", q(observations[k].accountTail)), ("account", q(id))])
        }

        let byName: (String, String) -> Bool = { $0.kCompare($1) < 0 }
        let out = obj([
            ("parserVersion", "\(SmsParser.VERSION)"), ("skeletonVersion", "\(Skeleton.VERSION)"),
            ("messages", arr(perMessage)),
            ("directions", "{" + messages.compactMap { m in chains.directions[m.id].map { q(m.id) + ":" + q($0.rawValue) } }
                .joined(separator: ",") + "}"),
            ("lines", "{" + messages.compactMap { m in chains.lineOf[m.id].map { q(m.id) + ":" + "\(lineNames[$0]!)" } }
                .joined(separator: ",") + "}"),
            ("templates", arr(templates.keys.kSortedWith(byName).map { key in
                let t = templates[key]!
                return obj([("key", q(t.key)), ("sender", q(t.sender)), ("count", "\(t.count)"), ("sampleId", q(t.sampleId)),
                            ("guess", q(t.guess?.rawValue)),
                            ("confidence", String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), Double(t.confidence))),
                            ("provenOut", "\(t.provenOut)"), ("provenIn", "\(t.provenIn)"),
                            ("proven", "\(TemplateInference.isProven(t))")])
            })),
            ("accounts", arr(accounts.map { a in
                obj([("id", q(a.id)), ("name", q(a.name)), ("bankName", q(a.bankName)), ("last4", q(a.last4)),
                     ("currency", q(a.currency)), ("opening", "\(a.openingBalanceMinor)"), ("openingAt", "\(a.openingAtMillis)"),
                     ("senderIds", arr(a.senderIds.kSortedWith(byName).map(q))), ("needsBalance", "\(a.needsBalance)"),
                     ("aliases", arr(a.aliases.kSortedWith(byName).map(q))), ("color", "\(a.color)")])
            })),
            ("routes", "{" + routes.joined(separator: ",") + "}"),
        ])
        return try! JSONSerialization.jsonObject(with: Data(out.utf8)) as! [String: Any]
    }

    func same(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case (let x as NSObject, let y as NSObject): return x.isEqual(y)
        default: return false
        }
    }

    func show(_ v: Any?) -> String {
        guard let v, !(v is NSNull) else { return "null" }
        guard JSONSerialization.isValidJSONObject(v),
              let d = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys]) else { return "\(v)" }
        return String(decoding: d, as: UTF8.self)
    }

    // ── the comparisons ──

    @Test func theCorpusWasWrittenByThisParserAndSkeleton() throws {
        let want = try Self.expected()
        #expect("\(want["parserVersion"]!)" == "\(SmsParser.VERSION)", "regenerate the corpus: tools/parity/run.sh")
        #expect("\(want["skeletonVersion"]!)" == "\(Skeleton.VERSION)", "regenerate the corpus: tools/parity/run.sh")
    }

    @Test func everyMessageReadsAsAndroidReadsIt() throws {
        let messages = try Self.messages()
        let want = try Self.expected()["messages"] as! [[String: Any]]
        let got = run(messages)["messages"] as! [[String: Any]]
        #expect(got.count == want.count)
        for (i, (w, g)) in zip(want, got).enumerated() {
            for key in w.keys.sorted() where !same(w[key], g[key]) {
                Issue.record("\(messages[i].id) \(key)\n  Android: \(show(w[key]))\n  Swift:   \(show(g[key]))\n  message: \(messages[i].body)")
            }
        }
    }

    @Test func balanceLinesAndProofsMatch() throws {
        let want = try Self.expected(), got = run(try Self.messages())
        for key in ["directions", "lines"] {
            #expect(same(want[key], got[key]), "\(key)\n  Android: \(show(want[key]))\n  Swift:   \(show(got[key]))")
        }
    }

    @Test func kindsAndTheirProofsMatch() throws {
        let want = try Self.expected()["templates"] as! [[String: Any]]
        let got = run(try Self.messages())["templates"] as! [[String: Any]]
        #expect(got.count == want.count)
        for (w, g) in zip(want, got) where !same(w as NSDictionary, g as NSDictionary) {
            Issue.record("kind\n  Android: \(show(w))\n  Swift:   \(show(g))")
        }
    }

    @Test func theSameAccountsAreFoundAndEveryRecordGoesToTheSameOne() throws {
        let want = try Self.expected(), got = run(try Self.messages())
        let wa = want["accounts"] as! [[String: Any]], ga = got["accounts"] as! [[String: Any]]
        #expect(ga.count == wa.count)
        for (w, g) in zip(wa, ga) where !same(w as NSDictionary, g as NSDictionary) {
            Issue.record("account\n  Android: \(show(w))\n  Swift:   \(show(g))")
        }
        let wr = want["routes"] as! [String: Any], gr = got["routes"] as! [String: Any]
        for id in Set(wr.keys).union(gr.keys).sorted() where !same(wr[id], gr[id]) {
            Issue.record("route \(id)\n  Android: \(show(wr[id]))\n  Swift:   \(show(gr[id]))")
        }
    }
}
