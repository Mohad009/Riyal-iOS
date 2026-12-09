import Foundation

/// Pure message parser. Port of `data/SmsParser.kt`; keep it line-for-line with Android.
///
/// Contract, in order:
///  1. Keyword gate; adverts, money that did not move and notices are skipped.
///  2. Amount extraction: currency-tagged numbers first, balance-adjacent ones excluded,
///     the candidate closest to the keyword wins.
///  3. Merchant / counterparty via "at … / to … / from …" (and Arabic) patterns.
///  4. Account context: the balance quoted and the account tail it was quoted for.
///
/// Every decision is appended to a trace so the UI can show exactly what happened.
public final class SmsParser: @unchecked Sendable {

    public enum Result: Hashable, Sendable {
        case parsed(Parsed)
        case needsReview(NeedsReview)
        case skipped(ParseNote)

        public var parsed: Parsed? { if case .parsed(let p) = self { return p } else { return nil } }
        public var needsReview: NeedsReview? { if case .needsReview(let r) = self { return r } else { return nil } }
        public var skipped: ParseNote? { if case .skipped(let n) = self { return n } else { return nil } }
    }

    public struct Parsed: Hashable, Sendable {
        public var amountMinor: Int64
        public var currency: String
        public var direction: Direction
        public var merchant: String?
        public var confidence: Int
        public var trace: [ParseNote]
        /// The balance the bank quoted in this message, if it quoted one.
        public var balanceMinor: Int64?
        /// The currency of `balanceMinor` (a purchase abroad spends dollars from rials).
        public var balanceCurrency: String?
        /// Last digits of the account this message is about.
        public var accountTail: String?
        /// Whether that tail is a card's last digits rather than an account number.
        public var tailIsCard: Bool = false
        /// The digits before the mask in a masked account number: the branch.
        public var accountHead: String?
        /// Every group of digits a masked account number shows, settled across the bank's
        /// messages by `AccountDiscovery.resolveMaskedTails`.
        public var accountGroups: [String]?
        /// The wording suggests moving money between accounts rather than spending.
        public var transferHint: Bool = false
        /// The message names both ends itself: a whole transfer on its own.
        public var selfTransferTo: String?
        /// The bank's own timestamp for the transaction.
        public var bankStamp: String?

        public init(amountMinor: Int64, currency: String, direction: Direction, merchant: String?, confidence: Int,
                    trace: [ParseNote], balanceMinor: Int64? = nil, balanceCurrency: String? = nil,
                    accountTail: String? = nil, tailIsCard: Bool = false, accountHead: String? = nil,
                    accountGroups: [String]? = nil, transferHint: Bool = false, selfTransferTo: String? = nil,
                    bankStamp: String? = nil) {
            self.amountMinor = amountMinor; self.currency = currency; self.direction = direction
            self.merchant = merchant; self.confidence = confidence; self.trace = trace
            self.balanceMinor = balanceMinor; self.balanceCurrency = balanceCurrency
            self.accountTail = accountTail; self.tailIsCard = tailIsCard; self.accountHead = accountHead
            self.accountGroups = accountGroups; self.transferHint = transferHint
            self.selfTransferTo = selfTransferTo; self.bankStamp = bankStamp
        }
    }

    public struct NeedsReview: Hashable, Sendable {
        public var reason: String
        public var trace: [ParseNote]
        /// What was readable even though the message as a whole was not.
        public var amountMinor: Int64?
        public var currency: String?
        public var merchant: String?
        /// Words that would make it readable next time, best first. Never adopted automatically.
        public var suggestedWords: [String] = []

        public init(reason: String, trace: [ParseNote], amountMinor: Int64? = nil, currency: String? = nil,
                    merchant: String? = nil, suggestedWords: [String] = []) {
            self.reason = reason; self.trace = trace; self.amountMinor = amountMinor
            self.currency = currency; self.merchant = merchant; self.suggestedWords = suggestedWords
        }
    }

    private let expense: [String]
    private let income: [String]
    private let defaultCurrency: String

    public init(expenseKeywords: [String], incomeKeywords: [String], defaultCurrency: String = "OMR") {
        expense = expenseKeywords.map { $0.kTrim.lowercased() }.filter { !$0.isEmpty }
        income = incomeKeywords.map { $0.kTrim.lowercased() }.filter { !$0.isEmpty }
        self.defaultCurrency = defaultCurrency
    }

    /// `fields` are where messages like this one keep their facts; they win over the rules
    /// below for the parts they place.
    public func parse(_ rawBody: String, _ fields: TemplateFields? = nil) -> Result {
        var trace: [ParseNote] = []
        let body = normalize(rawBody)
        if body != rawBody { trace.append(ParseNote("trace_normalized")) }
        let lower = body.lowercased()

        // 1 ── keyword gate
        var hits: [KeywordHit] = []
        for kw in expense {
            let p = lower.kIndexOf(kw)
            if p >= 0 { hits.append(KeywordHit(keyword: kw, pos: p, direction: .EXPENSE)) }
        }
        for kw in income {
            let p = lower.kIndexOf(kw)
            if p >= 0 { hits.append(KeywordHit(keyword: kw, pos: p, direction: .INCOME)) }
        }
        // 1b ── advertising gate.
        if let advert = Self.ADVERT_WORDS.first(where: { wordIn(lower, $0) }) {
            return .skipped(ParseNote("skip_advert", [.text(advert)]))
        }
        // 1c ── money that did not move.
        if let notMoved = Self.NOT_MOVED_WORDS.first(where: { wordIn(lower, $0) }) {
            return .skipped(ParseNote("skip_not_moved", [.text(notMoved)]))
        }
        // 1c' ── news that a payment is on its way.
        if let notice = Self.INFO_ONLY_WORDS.first(where: { wordIn(lower, $0) }) {
            return .skipped(ParseNote("skip_info_only", [.text(notice)]))
        }
        // 1d ── no keyword, but possibly still a transaction.
        if hits.isEmpty { return unknownDirection(body, lower, &trace, fields) }
        hits = hits.kSortedBy(\.pos)
        let hit = hits[0]
        var confidence = 100
        trace.append(ParseNote("trace_keyword", [
            .text(hit.keyword),
            .note(ParseNote(hit.direction == .EXPENSE ? "log_word_out" : "log_word_in")),
        ]))
        if hits.contains(where: { $0.direction != hit.direction }) {
            confidence -= 20
            trace.append(ParseNote("trace_both_directions"))
        }
        return read(body, lower, hit, &trace, confidence, fields)
    }

    /// Reads `rawBody` as money moving in `direction`, whatever its words say. Nil when
    /// there is no usable amount.
    public func parseAs(_ rawBody: String, _ direction: Direction, _ fields: TemplateFields? = nil) -> Parsed? {
        let body = normalize(rawBody)
        let lower = body.lowercased()
        if Self.INFO_ONLY_WORDS.contains(where: { wordIn(lower, $0) }) { return nil }
        let all = findAmounts(body, lower)
        let usable = all.filter { !$0.nearBalance }
        let anchor: Candidate
        if let i = fields?.amount, i >= 0, i < all.count {
            anchor = all[i]
        } else if let c = usable.first(where: { c in c.currencyToken.map(tokenToIso) == defaultCurrency }) {
            anchor = c
        } else if let c = usable.first {
            anchor = c
        } else {
            return nil
        }
        var trace: [ParseNote] = []
        if body != rawBody { trace.append(ParseNote("trace_normalized")) }
        return read(body, lower, KeywordHit(keyword: "", pos: anchor.pos, direction: direction), &trace, 90, fields).parsed
    }

    /// Everything after the direction is settled: amount, counterparty, account.
    private func read(_ body: String, _ lower: String, _ hit: KeywordHit, _ trace: inout [ParseNote],
                      _ startConfidence: Int, _ fields: TemplateFields? = nil) -> Result {
        var confidence = startConfidence

        // 2 ── amount
        let candidates = findAmounts(body, lower)
        if candidates.isEmpty {
            trace.append(ParseNote("trace_no_candidates"))
        } else {
            trace.append(ParseNote("trace_candidates", [.text(candidates.map { c in
                c.raw + (c.currencyToken.map { " [\($0)]" } ?? "")
            }.joined(separator: "; "))]))
            if candidates.contains(where: \.nearBalance) {
                trace.append(ParseNote("trace_candidates_balance"))
            }
        }
        if candidates.isEmpty { return .needsReview(NeedsReview(reason: ReviewReason.NO_AMOUNT, trace: trace)) }
        let placed = fields?.amount.flatMap { i in i >= 0 && i < candidates.count ? candidates[i] : nil }
        let usable = candidates.filter { !$0.nearBalance }
        if usable.isEmpty && placed == nil { return .needsReview(NeedsReview(reason: ReviewReason.BALANCE_ONLY, trace: trace)) }
        let home = usable.filter { c in c.currencyToken.map(tokenToIso) == defaultCurrency }
        let chosen = placed ?? (home.isEmpty ? usable : home).kMinBy { abs($0.pos - hit.pos) }!

        var currency = chosen.currencyToken.map(tokenToIso)
        if currency == nil {
            currency = defaultCurrency
            confidence -= 15
            trace.append(ParseNote("trace_default_currency", [.text(defaultCurrency)]))
        }
        let cur = currency!
        guard let value = Numerals.parseBigDecimal(chosen.raw.replacingOccurrences(of: ",", with: "")) else {
            return .needsReview(NeedsReview(reason: ReviewReason.AMOUNT_UNPARSABLE + ReviewReason.SEPARATOR + chosen.raw, trace: trace))
        }
        if value <= 0 { return .skipped(ParseNote("skip_amount_zero")) }
        let minor = Money.toMinor(value, cur)
        trace.append(ParseNote("trace_amount", [.text(cur), .text(Self.plainString(chosen.raw))]))

        // 3 ── merchant / counterparty
        let merchant: String?
        if fields?.noShop == true {
            merchant = nil
        } else if let f = fields, f.shopAfter != nil {
            merchant = shopIn(body, f) ?? findMerchant(body, hit.pos, hit.direction, lower)
        } else {
            merchant = findMerchant(body, hit.pos, hit.direction, lower)
        }
        if let merchant {
            trace.append(ParseNote("trace_merchant", [.text(merchant)]))
        } else {
            confidence -= 10
            trace.append(ParseNote("trace_no_merchant"))
        }

        // 4 ── account context
        let balanceCandidate: Candidate?
        switch fields?.balance {
        case nil:
            balanceCandidate = candidates.last { $0.nearBalance && $0.pos != chosen.pos }
        case TemplateFields.NO_BALANCE?:
            balanceCandidate = nil
        case let placedBalance?:
            balanceCandidate = (placedBalance >= 0 && placedBalance < candidates.count ? candidates[placedBalance] : nil)
                .flatMap { $0.pos != chosen.pos ? $0 : nil }
        }
        let balanceCurrency = balanceCandidate?.currencyToken.map(tokenToIso) ?? cur
        let balanceMinor = balanceCandidate.flatMap { c in
            Numerals.parseBigDecimal(c.raw.replacingOccurrences(of: ",", with: "")).map { Money.toMinor($0, balanceCurrency) }
        }
        if let balanceMinor {
            trace.append(ParseNote("trace_balance", [.text(Money.format(balanceMinor, balanceCurrency))]))
        }
        let tail = findAccountTail(body)
        let accountTail = tail?.digits
        if let tail {
            trace.append(ParseNote(tail.fromCard ? "trace_card_ending" : "trace_account_ending", [.text(tail.digits)]))
        }
        let transferHint = Self.TRANSFER_WORDS.contains { lower.kContains($0) }
        if transferHint { trace.append(ParseNote("trace_transfer_hint")) }
        let selfTransferTo = Self.SELF_TRANSFER.find(body).map { $0.groupValues[1] }
            .map { $0.kTakeLastWhile(KotlinText.isDigit) }
            .flatMap { $0.kLength >= 3 ? $0 : nil }
            .map { $0.kTakeLast(4) }
        if let selfTransferTo {
            trace.append(ParseNote("trace_self_transfer", [.text(selfTransferTo)]))
        }
        let bankStamp = findBankStamp(body)
        if let bankStamp { trace.append(ParseNote("trace_bank_stamp", [.text(bankStamp)])) }
        if let f = fields, f.placesAnything {
            trace.append(ParseNote(f.taught ? "trace_fields_taught" : "trace_fields_learned"))
        }

        return .parsed(Parsed(
            amountMinor: minor,
            currency: cur,
            direction: hit.direction,
            merchant: merchant,
            confidence: min(max(confidence, 5), 100),
            trace: trace,
            balanceMinor: balanceMinor,
            balanceCurrency: balanceMinor != nil ? balanceCurrency : nil,
            accountTail: accountTail,
            tailIsCard: tail?.fromCard == true,
            accountHead: tail?.head,
            accountGroups: tail?.groups,
            transferHint: transferHint,
            selfTransferTo: selfTransferTo,
            bankStamp: bankStamp
        ))
    }

    /// A bank taking a payment back: its amount, or nil when the message is not one.
    public func reversalOf(_ rawBody: String) -> Parsed? {
        let lower = normalize(rawBody).lowercased()
        if !Self.REVERSAL_WORDS.contains(where: { wordIn(lower, $0) }) { return nil }
        return parseAs(rawBody, .INCOME)
    }

    // ─────────────────── where a kind keeps its facts ───────────────────

    /// One amount a message quotes, in the order it quotes them: what `TemplateFields` counts.
    public struct AmountChoice: Hashable, Sendable {
        public var raw: String
        public var currency: String
        /// In the currency's minor units; nil when the figure does not read.
        public var minor: Int64?
        /// Behind "bal" or "رصيد", where the rules look for a balance.
        public var nearBalance: Bool

        public init(raw: String, currency: String, minor: Int64?, nearBalance: Bool) {
            self.raw = raw; self.currency = currency; self.minor = minor; self.nearBalance = nearBalance
        }
    }

    /// Every amount `rawBody` quotes, in order.
    public func amountChoices(_ rawBody: String) -> [AmountChoice] {
        let body = normalize(rawBody)
        return findAmounts(body, body.lowercased()).map { c in
            let currency = c.currencyToken.map(tokenToIso) ?? defaultCurrency
            return AmountChoice(
                raw: c.raw,
                currency: currency,
                minor: Numerals.parseBigDecimal(c.raw.replacingOccurrences(of: ",", with: "")).map { Money.toMinor($0, currency) },
                nearBalance: c.nearBalance
            )
        }
    }

    /// Names in `rawBody` that could be the shop or the person, cleaned as the reader would.
    public func shopChoices(_ rawBody: String) -> [String] {
        let body = normalize(rawBody)
        var out: [String] = []
        func add(_ s: String) { if !out.contains(s) { out.append(s) } }
        for rx in [Self.atPattern, Self.toPattern, Self.fromPattern, Self.viaPattern,
                   Self.atPatternAr, Self.toPatternAr, Self.fromPatternAr, Self.viaPatternAr] {
            for m in rx.findAll(body) { if let c = cleanMerchant(m.groupValues[1]) { add(c) } }
        }
        let names = body.kAny(isArabicLetter) ? Self.latinRun : Self.capsName
        for m in names.findAll(body) {
            if m.value.kLength < 3 || Self.currencyOnly.matches(m.value.kTrim) { continue }
            if let c = cleanMerchant(m.value) { add(c) }
        }
        return Array(out.prefix(Self.MAX_SHOP_CHOICES))
    }

    /// `fields` with where `shop` sits in `rawBody`. Nil when `shop` is not in the message,
    /// or nothing but numbers comes before it.
    public func placeShop(_ rawBody: String, _ shop: String, _ fields: TemplateFields) -> TemplateFields? {
        let body = normalize(rawBody)
        let at = body.kIndexOf(shop, ignoreCase: true)
        guard at >= 0 else { return nil }
        guard let before = Self.letters.findAll(body.k(0, at)).last else { return nil }
        let nth = wordPattern(before.value).findAll(body.k(0, before.first)).count
        let next = Self.nextWord.find(body.k(from: at + shop.kLength))?.groupValues[1]
        var out = fields
        out.shopAfter = before.value.lowercased()
        out.shopAfterNth = nth
        out.shopUntil = next?.lowercased()
        out.noShop = false
        return out
    }

    /// The shop where `fields` say this kind of message keeps it.
    private func shopIn(_ body: String, _ fields: TemplateFields) -> String? {
        guard let after = fields.shopAfter else { return nil }
        let all = wordPattern(after).findAll(body)
        guard fields.shopAfterNth >= 0, fields.shopAfterNth < all.count else { return nil }
        let m = all[fields.shopAfterNth]
        let rest = Self.leadingNoise.replace(body.k(from: m.last + 1), "")
        let end = fields.shopUntil.flatMap { wordPattern($0).find(rest)?.first }
            ?? Self.shopEnd.find(rest)?.first
            ?? rest.kLength
        return cleanMerchant(rest.k(0, min(end, Self.SHOP_SPAN)))
    }

    private func wordPattern(_ word: String) -> JRegex {
        JRegex("(?i)(?<!\\p{L})" + JRegex.quote(word) + "(?!\\p{L})")
    }

    // ───────────────────────────── internals ─────────────────────────────

    /// A message with no direction word: readable enough to ask about, or not worth it.
    private func unknownDirection(_ body: String, _ lower: String, _ trace: inout [ParseNote], _ fields: TemplateFields?) -> Result {
        let candidates = findAmounts(body, lower)
        let placed = fields?.amount.flatMap { i in i >= 0 && i < candidates.count ? candidates[i] : nil }
        let usable = candidates.filter { !$0.nearBalance }
        if placed == nil && usable.count != 1 {
            return .skipped(usable.isEmpty
                ? ParseNote("skip_no_kw_no_amount")
                : ParseNote("skip_no_kw_many_amounts", [.int(usable.count)]))
        }
        let chosen = placed ?? usable[0]
        let currency = chosen.currencyToken.map(tokenToIso) ?? defaultCurrency
        guard let value = Numerals.parseBigDecimal(chosen.raw.replacingOccurrences(of: ",", with: "")) else {
            return .skipped(ParseNote("skip_no_kw_unparsable"))
        }
        if value <= 0 { return .skipped(ParseNote("skip_no_kw_zero")) }

        trace.append(ParseNote("trace_no_keyword"))
        trace.append(ParseNote("trace_one_amount", [.text(currency), .text(Self.plainString(chosen.raw))]))
        let words = suggestKeywords(lower, chosen.pos)
        if !words.isEmpty {
            trace.append(ParseNote("trace_suggest_words", [.text(words.joined(separator: ", "))]))
        }
        trace.append(ParseNote("trace_asking"))
        let shop: String? = {
            guard let f = fields, f.shopAfter != nil, !f.noShop else { return nil }
            return shopIn(body, f)
        }()
        return .needsReview(NeedsReview(
            reason: ReviewReason.DIRECTION_UNKNOWN,
            trace: trace,
            amountMinor: Money.toMinor(value, currency),
            currency: currency,
            merchant: shop,
            suggestedWords: words
        ))
    }

    /// The words a bank put immediately before the amount, offered as the keyword to adopt.
    private func suggestKeywords(_ lower: String, _ amountPos: Int) -> [String] {
        let words = Self.nonLetters.split(lower.kTake(amountPos))
            .filter { $0.kLength >= 2 && !Self.NOISE_WORDS.contains($0) && !Self.maskRun.matches($0) }
        guard let last = words.last else { return [] }
        let pair = words.count >= 2 ? words[words.count - 2] + " " + last : nil
        let single = words.last { !Self.WEAK_ALONE.contains($0) }
        var out: [String] = []
        for w in [pair, single].compactMap({ $0 }) where !expense.contains(w) && !income.contains(w) && !out.contains(w) {
            out.append(w)
        }
        return out
    }

    private struct KeywordHit { let keyword: String; let pos: Int; let direction: Direction }

    private struct Candidate { let raw: String; let currencyToken: String?; let pos: Int; let nearBalance: Bool }

    private func findAmounts(_ body: String, _ lower: String) -> [Candidate] {
        var out: [Candidate] = []
        for m in Self.curFirst.findAll(body) {
            let numRange = m.groupRanges[2]!
            out.append(Candidate(raw: m.groupValues[2], currencyToken: m.groupValues[1], pos: numRange.lowerBound,
                                 nearBalance: isNearBalance(lower, numRange.lowerBound)))
        }
        for m in Self.curAfter.findAll(body) {
            let numRange = m.groupRanges[1]!
            out.append(Candidate(raw: m.groupValues[1], currencyToken: m.groupValues[2], pos: numRange.lowerBound,
                                 nearBalance: isNearBalance(lower, numRange.lowerBound)))
        }
        if out.isEmpty {
            for m in Self.bareAmount.findAll(body) {
                out.append(Candidate(raw: m.value, currencyToken: nil, pos: m.first, nearBalance: isNearBalance(lower, m.first)))
            }
        }
        return out.kDistinctBy(\.pos).kSortedBy(\.pos)
    }

    private func isNearBalance(_ lower: String, _ pos: Int) -> Bool {
        let ctx = lower.k(max(0, pos - 22), pos)
        return ctx.kContains("bal") || ctx.kContains("رصيد")
    }

    /// The bank's own transaction time, normalised.
    private func findBankStamp(_ body: String) -> String? {
        Self.bankStampPattern.find(body).map { $0.groupValues[1] + " " + $0.groupValues[2] }
    }

    /// The digits a message quotes, and whether they name a card or an account.
    private struct Tail { let digits: String; let fromCard: Bool; var head: String? = nil; var groups: [String]? = nil }

    private func findAccountTail(_ body: String) -> Tail? {
        var card: Tail?
        var best: Tail?
        var bestScore = -1
        for m in Self.accountTailPattern.findAll(body) {
            let written = m.groupValues[1].kTrimEnd { !KotlinText.isDigit($0) && !KotlinText.isLetter($0) }
            if Self.amountLike.matches(written) { continue }
            let rest = body.k(from: m.groupRanges[1]!.lowerBound + written.kLength)
            if written.kAll(KotlinText.isDigit) && Self.hiddenEnd.containsMatch(in: rest) { continue }
            let token = written
            let digits = token.kTakeLastWhile(KotlinText.isDigit)
            let lead = token.kTakeWhile(KotlinText.isDigit)
            if !lead.isEmpty && lead == digits && token.kAny(Self.isMask) { continue }
            if digits.kLength < 3 { continue }
            let keyword = m.groupValues[0].kTrimStartWS.lowercased()
            if keyword.kStartsWith("card") {
                if card == nil { card = Tail(digits: digits.kTakeLast(4), fromCard: true) }
                continue
            }
            let masked = token.kAny(Self.isMask)
            let score = (isYours(body, m.first, keyword) ? 2 : 0) + (masked ? 1 : 0)
            if score > bestScore {
                let headDigits = token.kTakeWhile(KotlinText.isDigit)
                let head = masked && headDigits.kLength >= 3 ? headDigits : nil
                let groupList = Self.digitGroups.findAll(token).map(\.value)
                let groups = masked && groupList.count >= 2 ? groupList : nil
                best = Tail(digits: digits.kTakeLast(4), fromCard: false, head: head, groups: groups)
                bestScore = score
            }
        }
        return best ?? card
    }

    /// "your a/c", "ur account", "حسابك", "حسابكم": the customer's own account.
    private func isYours(_ body: String, _ at: Int, _ keyword: String) -> Bool {
        let word = keyword.kTakeWhile(KotlinText.isLetter)
        if word.kStartsWith("حساب") { return word.kEndsWith("ك") || word.kEndsWith("كم") }
        let before = body.k(max(0, at - 8), at).lowercased().kTrimEndWS
        return before.kEndsWith("your") || before == "ur" || before.kEndsWith(" ur")
    }

    private func tokenToIso(_ token: String) -> String {
        let t = Self.dotOrSpace.replace(token.uppercased(), "")
        switch t {
        case "RO", "رع": return "OMR"
        case "SR", "رس": return "SAR"
        case "DHS", "دإ": return "AED"
        case "RS", "₹": return "INR"
        case "$", "US$": return "USD"
        case "€": return "EUR"
        case "£": return "GBP"
        default: return t
        }
    }

    private func findMerchant(_ body: String, _ keywordPos: Int, _ direction: Direction, _ lower: String) -> String? {
        let patterns = direction == .INCOME
            ? [Self.fromPattern, Self.viaPattern, Self.atPattern, Self.fromPatternAr, Self.viaPatternAr, Self.atPatternAr]
            : [Self.atPattern, Self.toPattern, Self.viaPattern, Self.atPatternAr, Self.toPatternAr, Self.viaPatternAr]
        for rx in patterns {
            let sorted = rx.findAll(body).kSortedBy { abs($0.first - keywordPos) }
            for m in sorted {
                if let c = cleanMerchant(m.groupValues[1]) { return c }
            }
        }
        if lower.kAny(isArabicLetter) {
            for m in Self.latinRun.findAll(body) {
                if m.value.kLength < 3 { continue }
                if let c = cleanMerchant(m.value) { return c }
            }
        }
        return lower.kContains("atm") ? "ATM" : nil
    }

    private func isArabicLetter(_ c: UInt16) -> Bool { c >= 0x0600 && c <= 0x06FF }

    private func cleanMerchant(_ raw: String) -> String? {
        var s = raw.kSubstringBefore("\\").kTrim
        s = Self.cutTail.replace(s, "")
        s = Self.cutTailAr.replace(s, "")
        s = Self.tillPrefix.replace(s, "")
        s = Self.digitTail.replace(s, "")
        s = Self.doubleSpace.replace(s, " ")
        s = s.kTrim { KotlinText.isWhitespace($0) || Self.TRIM_CHARS.contains($0) }
        s = UserRule.stripDangling(s)
        if s.kLength < 2 { return nil }
        if Self.notAName.matches(s) { return nil }
        if s.lowercased().kStartsWith("a/c") { return nil }
        let bare = s.kRemovePrefix("ال")
        if bare.kStartsWith("حساب") || bare.kStartsWith("رصيد") { return nil }
        return s.kTake(40)
    }

    /// Latin digits, without the invisible marks Arabic messages carry around their numbers,
    /// and with full-width masks as plain ones.
    private func normalize(_ s: String) -> String {
        var out = Self.invisibleMarks.replace(Numerals.latin(s), "")
        out = out.kReplace(0xFF03, 0x23) // ＃ → #
        out = out.kReplace(0xFF0A, 0x2A) // ＊ → *
        out = out.kReplace(0x25CF, 0x2022) // ● → •
        return pointsInPlace(out)
    }

    /// ".543 OMR", "OMR .543" and, in Arabic, "543. OMR" put back as "0.543", only beside
    /// a currency.
    private func pointsInPlace(_ s: String) -> String {
        var out = Self.pointFirst.replace(s) { $0.groupValues[1] + "0." + $0.groupValues[2] }
        out = Self.pointFirstAfterCurrency.replace(out) { $0.groupValues[1] + "0." + $0.groupValues[2] }
        if out.kAny(isArabicLetter) {
            out = Self.pointLast.replace(out) { $0.groupValues[1] + "0." + $0.groupValues[2] }
        }
        return out
    }

    private func wordIn(_ hay: String, _ phrase: String) -> Bool {
        guard let first = phrase.utf16.first, first >= 0x61, first <= 0x7A else { return hay.kContains(phrase) }
        var from = 0
        let pl = phrase.kLength, hl = hay.kLength
        while from <= hl - pl {
            let at = hay.kIndexOf(phrase, from)
            if at < 0 { return false }
            if at == 0 || !KotlinText.isLetter(hay.kChar(at - 1)) { return true }
            from = at + 1
        }
        return false
    }

    /// `BigDecimal(raw).toPlainString()` for a figure the amount patterns matched: commas
    /// out, leading zeros out, scale kept ("1.250" stays "1.250").
    static func plainString(_ raw: String) -> String {
        let flat = raw.replacingOccurrences(of: ",", with: "")
        let parts = flat.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        var whole = String(parts[0].drop(while: { $0 == "0" }))
        if whole.isEmpty { whole = "0" }
        return parts.count > 1 ? whole + "." + parts[1] : whole
    }

    // MARK: - Patterns and word lists (companion object)

    /// Bumped whenever anything here changes what a message parses to. Keep Android's value.
    public static let VERSION = 14

    static let digitGroups = JRegex("[0-9]{2,}")
    static let hiddenEnd = JRegex("^\\s*[Xx*#\\u2022]{2,}(?!\\s*\\d)")
    static let invisibleMarks = JRegex("[\\u200B-\\u200F\\u202A-\\u202E\\u2066-\\u2069\\u061C\\uFEFF]")

    public static let NUM = #"\d{1,3}(?:,\d{3})+(?:\.\d{1,3})?|\d+(?:\.\d{1,3})?"#

    public static let CUR = [
        "OMR", "R\\.?O\\.?", "ر\\.?\\s?ع\\.?",
        "SAR", "SR", "ر\\.?\\s?س\\.?",
        "AED", "DHS", "د\\.?\\s?إ\\.?",
        "KWD", "BHD", "QAR",
        "USD", "EUR", "GBP", "INR",
        "US\\$", "RS\\.?", "\\$", "€", "£", "₹",
    ].joined(separator: "|")

    static let curFirst = JRegex("(?i)(?:^|[\\s:(\\[])(\(CUR))\\s*(\(NUM))(?!\\d)")
    static let curAfter = JRegex("(?i)(\(NUM))\\s*(\(CUR))(?![\\p{L}\\d])")
    static let bareAmount = JRegex(#"\b\d[\d,]*\.\d{2,3}\b"#)

    static let atPattern = JRegex("(?i)\\b(?:at|@)\\s+([^.,;\\n]{2,48})")
    static let toPattern = JRegex("(?i)\\bto\\s+([^.,;\\n]{2,48})")
    static let fromPattern = JRegex("(?i)\\bfrom\\s+([^.,;\\n]{2,48})")
    static let viaPattern = JRegex("(?i)\\bvia\\s+([^.,;\\n]{2,48})")

    private static let NOT_LETTER = "(?<!\\p{L})"
    static let atPatternAr = JRegex("\(NOT_LETTER)(?:في|لدى)\\s+([^.,;\\n]{2,48})")
    static let toPatternAr = JRegex("\(NOT_LETTER)(?:إلى|الى)\\s+([^.,;\\n]{2,48})")
    static let fromPatternAr = JRegex("\(NOT_LETTER)من\\s+([^.,;\\n]{2,48})")
    static let viaPatternAr = JRegex("\(NOT_LETTER)(?:عن\\s+طريق|بواسطة)\\s+([^.,;\\n]{2,48})")

    /// Digits, a run of mask, more digits, with spaces allowed around and inside the mask.
    private static let MASKED_SPACED = "\\d*[\\s\\u00A0]*(?:[Xx*#\\u2022][\\s\\u00A0]*){2,}\\d{2,}"

    static let accountTailPattern = JRegex(
        "(?i)(?:\\ba/c|\\bacc(?:t|ount)?\\b|\\bcard\\b|حساب\\p{L}*)" +
            "[\\s:]*" +
            "(?:(?:no\\.?|number|#|ending(?:\\s+in)?|رقم|المنتهية?)\\s*(?:ب|في|in)?[\\s:]*)?" +
            "(\(MASKED_SPACED)|[0-9Xx*#\\u2022.\\u2026-]{3,32})"
    )

    /// What a bank writes in place of the digits it hides: X x * # • … .
    static let MASK_CHARS: Set<UInt16> = [0x58, 0x78, 0x2A, 0x23, 0x2022, 0x2026, 0x2E]
    static func isMask(_ c: UInt16) -> Bool { MASK_CHARS.contains(c) }

    static let amountLike = JRegex(#"^\d+\.\d+$"#)
    static let latinRun = JRegex("[A-Za-z][A-Za-z0-9&'.\\- ]*[A-Za-z0-9]")

    private static let SELF_TRANSFER = JRegex(
        "(?i)(?:debited|خصم).{0,80}?(?:credited to (?:your )?a/?c|إلى حساب\\p{L}*)" +
            "[\\s:.]*(?:no\\.?|number|#|رقم)?[\\s:.]*(\(MASKED_SPACED)|[0-9Xx*#\\u2022.-]{3,32})",
        dotAll: true
    )

    private static let bankStampPattern = JRegex(#"(\d{4}[/-]\d{2}[/-]\d{2})\s*(\d{2}:\d{2}:\d{2})"#)

    static let maskRun = JRegex("x{2,}\\d*", ignoreCase: true)
    static let nonLetters = JRegex("[^\\p{L}]+")

    static let NOISE_WORDS: Set<String> = [
        "your", "you", "the", "this", "that", "and", "has", "have", "been",
        "omr", "rial", "rials", "riyal", "usd", "aed", "sar",
        "dear", "customer", "bank", "muscat", "meethaq", "info", "alert",
        "ريال", "عميلنا", "عميل", "بنك", "مسقط", "ميثاق",
    ]

    static let WEAK_ALONE: Set<String> = [
        "for", "was", "were", "is", "are", "of", "on", "at", "to", "from",
        "with", "by", "in", "an", "as", "card", "account", "amount", "transaction",
        "من", "إلى", "الى", "على", "في", "فى", "مع", "بطاقة", "حساب", "مبلغ",
    ]

    static let ADVERT_WORDS = [
        "t&c", "t & c", "terms and conditions", "apply now", "click here",
        "be among the winners", "win ", "prize", "cash bonus", "lucky draw",
        "enter the draw", "offer valid", "valid till", "unsubscribe", "stop:",
        "دخول السحب", "اربح", "جائزة", "الفائزين", "اشترك الآن", "العرض ساري",
        "لالغاء الاشتراك", "لإلغاء الاشتراك",
        "جوائز", "فرصة الفوز", "للمشاركة", "السحب أرسل", "بيسة للرسالة",
        "chance to win", "cash prizes", "to participate", "sms ",
    ]

    static let NOT_MOVED_WORDS = [
        "payment request", "request of omr", "please login to accept",
        "declined", "failed", "unsuccessful", "insufficient funds",
        "has been cancelled", "was cancelled", "reversal", "reversed",
        "طلب دفع", "حذف طلبك", "تم إلغاء", "تم الغاء", "لم تتم", "فشل",
        "رفض", "غير كافي", "غير كافية",
        "تفعيل", "ready to collect", "ready for collection",
    ]

    static let REVERSAL_WORDS = ["reversed", "reversal"]
    static let INFO_ONLY_WORDS = ["has been released", "released from"]

    static let TRANSFER_WORDS = [
        "transfer", "transferred", "trf ", "own account", "between accounts",
        "تحويل", "حوالة", "حوّل",
    ]

    static let cutTail = JRegex(
        "(?i)\\s+(?:on|dated|date|ref|reference|txn|trx|transaction|no|number|" +
            "a/c|acc|account|avl|available|bal|balance|ur|your|card|ending|has|was|is|" +
            "from|using)\\b.*"
    )

    static let cutTailAr = JRegex(
        "\\s+(?:في\\s+(?:ال)?حساب\\p{L}*|من\\s+(?:ال)?حساب\\p{L}*|إلى\\s+(?:ال)?حساب\\p{L}*|" +
            "(?:ال)?حساب\\p{L}*|بتاريخ|(?:ال)?رصيد\\p{L}*|ب[اإ]ستخدام|عن\\s+طريق|بواسطة|رقم|والتي).*",
        dotAll: true
    )

    static let dotOrSpace = JRegex("[.\\s]")
    static let tillPrefix = JRegex("^\\d{2,}\\s*-\\s*")
    static let digitTail = JRegex("[\\d/:\\-]{4,}\\s*$")
    static let doubleSpace = JRegex("\\s{2,}")
    static let notAName = JRegex(
        "(?i)^(?:x+\\d*|\\d+|you|yours?|jan|feb|mar|apr|may|jun|jul|aug|sept?|oct|nov|dec|" +
            "omr|r\\.?o|usd|aed|sar|otp|am|pm)$"
    )

    private static let pointFirst = JRegex("(?i)(^|[\\s(:])\\.(\\d{1,3})(?=\\s*(?:\(CUR))(?![\\p{L}\\d]))")
    private static let pointFirstAfterCurrency = JRegex("(?i)((?:^|[\\s(:])(?:\(CUR))\\s*)\\.(\\d{1,3})(?!\\d)")
    private static let pointLast = JRegex("(?i)(^|[\\s(:])(\\d{1,3})\\.(?=\\s*(?:\(CUR))(?![\\p{L}\\d])(?!\\s*\\d))")
    private static let capsName = JRegex("\\b[A-Z][A-Z&'.*\\-]+(?:\\s+[A-Z][A-Z&'.*\\-]*)*")
    private static let currencyOnly = JRegex("(?i)(?:\(CUR))")

    public static let MAX_SHOP_CHOICES = 6
    private static let SHOP_SPAN = 60

    private static let letters = JRegex("\\p{L}+")
    private static let nextWord = JRegex("^[\\s\\\\/*+,.-]*(\\p{L}+)")
    private static let leadingNoise = JRegex("^(?:\\s+|\\S*\\d\\S*|(?:\(CUR))(?!\\p{L}))+", ignoreCase: true)
    private static let shopEnd = JRegex("[.,;\\n]|\\s\\S*\\d")

    /// `.,;:-_*'"()+`
    static let TRIM_CHARS: Set<UInt16> = Set(".,;:-_*'\"()+".utf16)
}
