import Foundation

/// Backups made of parts, so a file can hold everything or only what is worth giving
/// someone else: the categories you made, the names you filed under them, the lists.
/// Bringing a file in replaces the records with its own and adds the rest to what is here.
///
/// A backup is the store's own JSON with only the chosen parts' keys in it, plus the
/// settings that belong to a part and the list of parts. The same file as Android's, so a
/// backup made on an Android phone comes in here.
public enum Backup {

    /// Senders never read, from settings.
    public static let IGNORED_SENDERS = "ignoredSenders"
    /// Senders read although they are not a bank, from settings.
    public static let ADDED_SENDERS = "addedSenders"
    /// Whether budgets are switched on, from settings.
    public static let BUDGETS_ON = "budgetsOn"
    /// Whether goals are switched on, from settings.
    public static let GOALS_ON = "goalsOn"

    /// The keys that live in settings rather than in the store's file.
    public static let SETTINGS_KEYS = [IGNORED_SENDERS, ADDED_SENDERS, BUDGETS_ON, GOALS_ON]

    /// What a backup can hold, each saved and brought back on its own.
    public enum Part: String, CaseIterable, Hashable, Sendable {
        /// The history read from the inbox, the accounts, and every edit made to them.
        case RECORDS
        /// The categories the user made.
        case CATEGORIES
        /// Names filed under a category without asking, names always asked about, and places merged.
        case RULES
        /// Kinds of message taught and dismissed, and senders ignored or added.
        case LISTS
        /// Budget plans and goals, and whether each is on; on iOS, subscriptions too.
        case BUDGETS

        public var label: String { "backup_part_" + rawValue.lowercased() }
        public var detail: String { label + "_detail" }

        public var keys: [String] {
            switch self {
            case .RECORDS:
                return ["txns", "reviews", "accounts", "transfers", "overrides", "accountOverrides",
                        "transferDecisions", "manualTransfers", "ignored", "archivedTxns", "deferred",
                        "senders", "needed", "templates", "summary"]
            case .CATEGORIES: return ["categories"]
            case .RULES: return ["rules", "askEachTime", "placeGroups"]
            case .LISTS: return ["skeleton", "labels", "fields", "muted", IGNORED_SENDERS, ADDED_SENDERS]
            // Subscriptions are iOS only: Android's backup leaves keys it doesn't know.
            case .BUDGETS: return ["budgets", BUDGETS_ON, "goals", GOALS_ON, "subscriptions", "notSubscriptions"]
            }
        }
    }

    /// Message text, which a backup can leave out.
    private static let TEXT = [("txns", "body"), ("reviews", "body"), ("muted", "sample"), ("templates", "body")]

    /// A backup of `parts`: `storeJson` is the store's file, and `settings` carries the
    /// `SETTINGS_KEYS`. Without `includeMessages` every message's text is blanked; its key
    /// stays, so the file still reads.
    public static func write(_ storeJson: String, _ settings: JSONObject, _ parts: Set<Part>, includeMessages: Bool) throws -> String {
        let all = try JSONObject(storeJson)
        for key in settings.keys { all.put(key, settings.opt(key)!) }
        let out = JSONObject()
        out.put("v", all.optInt("v", 0))
        out.put("parts", JSONArray(strings: Part.allCases.filter(parts.contains).map { $0.rawValue.lowercased() }))
        for part in Part.allCases where parts.contains(part) {
            for key in part.keys { if let v = all.opt(key) { out.put(key, v) } }
        }
        if !includeMessages { for (array, key) in TEXT { blank(out.optJSONArray(array), key) } }
        return out.description
    }

    public static func versionOf(_ json: String) throws -> Int { try JSONObject(json).optInt("v", 0) }

    /// The parts a backup holds, each with how many things are in it: the parts it was saved
    /// with, or - saved before a backup had parts - each part with anything in it.
    public static func contents(_ json: String) throws -> [Part: Int] {
        let root = try JSONObject(json)
        let listed: Set<Part>? = root.optJSONArray("parts").map { a in
            Set((0..<a.length).compactMap { i in Part.allCases.first { $0.rawValue.caseInsensitiveCompare(a.optString(i)) == .orderedSame } })
        }
        var out: [Part: Int] = [:]
        for part in Part.allCases {
            let n = sizeOf(root, part)
            if let listed { if listed.contains(part) { out[part] = n } } else if n > 0 { out[part] = n }
        }
        return out
    }

    private static func sizeOf(_ root: JSONObject, _ part: Part) -> Int {
        func a(_ key: String) -> Int { root.optJSONArray(key)?.length ?? 0 }
        switch part {
        case .RECORDS: return a("txns")
        case .CATEGORIES: return a("categories")
        case .RULES: return a("rules") + a("askEachTime") + a("placeGroups")
        case .LISTS: return (root.optJSONObject("labels")?.length ?? 0) + a("muted") + a(IGNORED_SENDERS) + a(ADDED_SENDERS)
        case .BUDGETS: return a("budgets") + a("goals") + a("subscriptions")
        }
    }

    public static func hasMessages(_ json: String) throws -> Bool {
        guard let rows = try JSONObject(json).optJSONArray("txns") else { return false }
        return rows.objects.contains { !$0.optString("body").isEmpty }
    }

    /// `theirs`' `parts` brought into `mine` - the store's file with the `SETTINGS_KEYS`
    /// added - which comes back changed:
    ///  - records and accounts replace these;
    ///  - a category with the name of one here (built in or made, same side of the ledger)
    ///    is that one; any other is added, under a new id if its own is taken. Rules,
    ///    budgets and records bring the categories they file into;
    ///  - rules, names asked about, taught and dismissed kinds, ignored and added senders,
    ///    budgets and goals are added where nothing here says otherwise.
    /// `builtIn` is every built-in category, in each language it is named in.
    @discardableResult
    public static func merge(_ mine: JSONObject, _ theirs: JSONObject, _ parts: Set<Part>, _ builtIn: [Category]) -> JSONObject {
        let ids = mergeCategories(mine, theirs, parts, builtIn)
        func idOf(_ theirId: String) -> String { ids[theirId] ?? theirId }
        let known = Set(builtIn.map(\.id)).union(objects(mine.optJSONArray("categories")).compactMap { try? $0.getString("id") })

        if parts.contains(.RECORDS) {
            for key in Part.RECORDS.keys {
                if let value = theirs.opt(key) { mine.put(key, value) } else { mine.remove(key) }
            }
            for t in objects(mine.optJSONArray("txns")) {
                let cat = t.optString("cat")
                if !cat.isEmpty { t.put("cat", idOf(cat)) }
            }
            if let o = mine.optJSONObject("overrides") {
                for k in o.keys { o.put(k, idOf(o.optString(k))) }
            }
            // Kinds of message fingerprinted another way match nothing here.
            if theirs.optInt("skeleton", Skeleton.VERSION) != Skeleton.VERSION { mine.remove("templates") }
        }
        if parts.contains(.RULES) { mergeRules(mine, theirs, idOf, known) }
        if parts.contains(.LISTS) { mergeLists(mine, theirs) }
        if parts.contains(.BUDGETS) { mergeBudgets(mine, theirs, idOf, known) }
        return mine
    }

    private static func arrayIn(_ o: JSONObject, _ key: String) -> JSONArray {
        if let a = o.optJSONArray(key) { return a }
        let a = JSONArray()
        o.put(key, a)
        return a
    }

    private static func objectIn(_ o: JSONObject, _ key: String) -> JSONObject {
        if let x = o.optJSONObject(key) { return x }
        let x = JSONObject()
        o.put(key, x)
        return x
    }

    /// Their category ids, each to the id it has here; the ones new to here are added.
    private static func mergeCategories(_ mine: JSONObject, _ theirs: JSONObject, _ parts: Set<Part>,
                                        _ builtIn: [Category]) -> [String: String] {
        let theirCats = objects(theirs.optJSONArray("categories"))
        if theirCats.isEmpty { return [:] }
        // Without the categories themselves, only those the chosen parts file into come.
        var wanted: Set<String>?
        if !parts.contains(.CATEGORIES) {
            var w = Set<String>()
            if parts.contains(.RULES) { objects(theirs.optJSONArray("rules")).forEach { w.insert($0.optString("c")) } }
            if parts.contains(.BUDGETS) {
                objects(theirs.optJSONArray("budgets")).forEach { b in b.optJSONObject("lines")?.keys.forEach { w.insert($0) } }
            }
            if parts.contains(.RECORDS) {
                objects(theirs.optJSONArray("txns")).forEach { w.insert($0.optString("cat")) }
                if let o = theirs.optJSONObject("overrides") { o.keys.forEach { w.insert(o.optString($0)) } }
            }
            wanted = w
        }
        let myCats = arrayIn(mine, "categories")
        func nameKey(_ name: String, _ income: Bool) -> String { name.kTrim.lowercased() + (income ? "|in" : "|out") }
        var byName: [String: String] = [:]
        for c in builtIn where byName[nameKey(c.name, c.income)] == nil { byName[nameKey(c.name, c.income)] = c.id }
        for c in objects(myCats) { byName[nameKey(c.optString("name"), c.optBoolean("income"))] = c.optString("id") }
        var used = Set(builtIn.map(\.id)).union(objects(myCats).map { $0.optString("id") })
        var out: [String: String] = [:]
        for c in theirCats {
            guard let id = try? c.getString("id"), let name = try? c.getString("name") else { continue }
            if let wanted, !wanted.contains(id) { continue }
            let key = nameKey(name, c.optBoolean("income"))
            if let same = byName[key] {
                out[id] = same
                continue
            }
            var newId = id
            var n = 2
            while used.contains(newId) { newId = id + "_" + String(n); n += 1 }
            used.insert(newId)
            myCats.put(c.copy().put("id", newId))
            byName[key] = newId
            out[id] = newId
        }
        return out
    }

    private static func mergeRules(_ mine: JSONObject, _ theirs: JSONObject, _ idOf: (String) -> String, _ known: Set<String>) {
        let rules = arrayIn(mine, "rules")
        let asked = arrayIn(mine, "askEachTime")
        var patterns = Set(objects(rules).compactMap { try? $0.getString("p") })
        var askedNames = Set(strings(asked))
        let categories = known.union(objects(mine.optJSONArray("categories")).compactMap { try? $0.getString("id") })
        for r in objects(theirs.optJSONArray("rules")) {
            guard let p = try? r.getString("p"), let c = (try? r.getString("c")).map(idOf) else { continue }
            if patterns.contains(p) || askedNames.contains(p) || !categories.contains(c) { continue }
            rules.put(JSONObject().put("p", p).put("c", c))
            patterns.insert(p)
        }
        for name in strings(theirs.optJSONArray("askEachTime")) {
            if patterns.contains(name) || askedNames.contains(name) { continue }
            asked.put(name)
            askedNames.insert(name)
        }
        // Merged places: one whose names are all new here comes in whole; one sharing a
        // name with a place merged here would put that name in two, and this phone's wins.
        let groups = arrayIn(mine, "placeGroups")
        var merged = Set(objects(groups).flatMap { strings($0.optJSONArray("m")) })
        for g in objects(theirs.optJSONArray("placeGroups")) {
            let names = strings(g.optJSONArray("m"))
            if names.contains(where: merged.contains) { continue }
            groups.put(g.copy())
            merged.formUnion(names)
        }
    }

    private static func mergeLists(_ mine: JSONObject, _ theirs: JSONObject) {
        // Taught kinds: keyed by the fingerprint, so theirs are taken as they are when it is
        // this one, carried over through the messages here when it is the one before.
        let labels = objectIn(mine, "labels")
        if let theirLabels = theirs.optJSONObject("labels") {
            var incoming: [(String, JSONObject)] = []
            switch theirs.optInt("skeleton", Skeleton.VERSION) {
            case Skeleton.VERSION:
                incoming = theirLabels.keys.compactMap { k in theirLabels.optJSONObject(k).map { (k, $0) } }
            case Skeleton.LEGACY_VERSION:
                var parsed: [String: TemplateLabel] = [:]
                for key in theirLabels.keys {
                    guard let l = theirLabels.optJSONObject(key), let kind = MessageKind(rawValue: l.optString("k")) else { continue }
                    parsed[key] = TemplateLabel(kind, l.optLong("at"))
                }
                incoming = Skeleton.carryOver(parsed, messagesIn(mine))
                    .sorted { $0.key.kCompare($1.key) < 0 }
                    .map { ($0.key, JSONObject().put("k", $0.value.kind.rawValue).put("at", $0.value.atMillis)) }
            default: break
            }
            for (key, label) in incoming where !labels.has(key) { labels.put(key, label) }
        }

        // Where kinds keep their facts: keyed by the fingerprint too, so only this one's
        // carry over; a kind this phone has its own answer for keeps it.
        if let theirFields = theirs.optJSONObject("fields"), theirs.optInt("skeleton", Skeleton.VERSION) == Skeleton.VERSION {
            let fields = objectIn(mine, "fields")
            for key in theirFields.keys where !fields.has(key) {
                if let f = theirFields.optJSONObject(key) { fields.put(key, f) }
            }
        }

        // Dismissed kinds, keyed afresh from their sample, the way the store loads them.
        let muted = arrayIn(mine, "muted")
        var mutedKeys = Set(objects(muted).map { $0.optString("t") })
        for m in objects(theirs.optJSONArray("muted")) {
            let sample = m.optString("sample")
            let key = !sample.kIsBlank ? Skeleton.of(m.optString("sen"), sample) : m.optString("t")
            if mutedKeys.contains(key) { continue }
            muted.put(m.copy().put("t", key))
            mutedKeys.insert(key)
        }

        // Senders: added to each list unless this phone put them on the other one.
        func lower(_ a: JSONArray?) -> Set<String> { Set(strings(a).map { $0.kTrim.lowercased() }) }
        let ignored = arrayIn(mine, IGNORED_SENDERS)
        let added = arrayIn(mine, ADDED_SENDERS)
        var myIgnored = lower(ignored)
        var myAdded = lower(added)
        for s in strings(theirs.optJSONArray(IGNORED_SENDERS)) {
            let k = s.kTrim.lowercased()
            if !myIgnored.contains(k) && !myAdded.contains(k) { ignored.put(s); myIgnored.insert(k) }
        }
        for s in strings(theirs.optJSONArray(ADDED_SENDERS)) {
            let k = s.kTrim.lowercased()
            if !myIgnored.contains(k) && !myAdded.contains(k) { added.put(s); myAdded.insert(k) }
        }
    }

    private static func mergeBudgets(_ mine: JSONObject, _ theirs: JSONObject, _ idOf: (String) -> String, _ known: Set<String>) {
        struct Period: Hashable { let start: Int64; let end: Int64 }
        let budgets = arrayIn(mine, "budgets")
        let categories = known.union(objects(mine.optJSONArray("categories")).compactMap { try? $0.getString("id") })
        var periods = Set(objects(budgets).map { Period(start: $0.optLong("start"), end: $0.optLong("end")) })
        var ids = Set(objects(budgets).compactMap { try? $0.getString("id") })
        for b in objects(theirs.optJSONArray("budgets")) {
            let period = Period(start: b.optLong("start"), end: b.optLong("end"))
            // A plan for the same dates is one already here: that one stays.
            if periods.contains(period) { continue }
            guard let ownId = try? b.getString("id") else { continue }
            let lines = JSONObject()
            if let l = b.optJSONObject("lines") {
                for k in l.keys {
                    let id = idOf(k)
                    if categories.contains(id), let v = try? l.getLong(k) { lines.put(id, v) }
                }
            }
            var id = ownId
            var n = 2
            while ids.contains(id) { id = ownId + "_" + String(n); n += 1 }
            ids.insert(id)
            periods.insert(period)
            budgets.put(b.copy().put("id", id).put("lines", lines))
        }
        if theirs.optBoolean(BUDGETS_ON) { mine.put(BUDGETS_ON, true) }

        // Goals: one with an id already here is that one, and this phone's stays.
        let goals = arrayIn(mine, "goals")
        var goalIds = Set(objects(goals).compactMap { try? $0.getString("id") })
        for g in objects(theirs.optJSONArray("goals")) {
            guard let id = try? g.getString("id"), goalIds.insert(id).inserted else { continue }
            goals.put(g.copy())
        }
        if theirs.optBoolean(GOALS_ON) { mine.put(GOALS_ON, true) }

        // Subscriptions (iOS only), as goals: one with an id already here is that one. One
        // following a shop a subscription here follows is that one too.
        let subs = arrayIn(mine, "subscriptions")
        var subIds = Set(objects(subs).compactMap { try? $0.getString("id") })
        var shops = Set(objects(subs).map { Subscriptions.key($0.optString("shop")) }.filter { !$0.isEmpty })
        for s in objects(theirs.optJSONArray("subscriptions")) {
            guard let id = try? s.getString("id"), !subIds.contains(id) else { continue }
            let shop = Subscriptions.key(s.optString("shop"))
            if !shop.isEmpty && shops.contains(shop) { continue }
            subIds.insert(id)
            if !shop.isEmpty { shops.insert(shop) }
            let copy = s.copy()
            if !copy.optString("cat").isEmpty { copy.put("cat", idOf(copy.optString("cat"))) }
            subs.put(copy)
        }
        if subs.length == 0 { mine.remove("subscriptions") }
        let not = Set(strings(mine.optJSONArray("notSubscriptions"))).union(strings(theirs.optJSONArray("notSubscriptions")))
        if !not.isEmpty { mine.put("notSubscriptions", JSONArray(strings: not.sorted { $0.kCompare($1) < 0 })) }
    }

    /// Every message the store holds, as (sender, text): what labels are carried over through.
    private static func messagesIn(_ store: JSONObject) -> [(String, String)] {
        ["templates", "txns", "reviews"].flatMap { array in
            objects(store.optJSONArray(array)).map { ($0.optString("sen"), $0.optString("body")) }
        }
    }

    private static func objects(_ a: JSONArray?) -> [JSONObject] { a?.objects ?? [] }

    private static func strings(_ a: JSONArray?) -> [String] {
        guard let a else { return [] }
        return (0..<a.length).map { a.optString($0) }.filter { !$0.kIsBlank }
    }

    private static func blank(_ rows: JSONArray?, _ key: String) {
        for row in objects(rows) where row.has(key) { row.put(key, "") }
    }
}
