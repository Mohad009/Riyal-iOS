import Foundation

/// Keyword → category mapping tuned for Oman plus the common international merchants.
/// The user's own rules always win, and every match reports which pattern fired so the
/// verbose log can explain itself.
public enum Categorizer {

    /// Bumped when the built-in keywords change what a record is filed under. It is in the
    /// scan's fingerprint, so the next scan reads everything again.
    public static let VERSION = 2

    public struct Match: Hashable, Sendable {
        public var categoryId: String
        public var pattern: String?
        public var source: ParseNote
    }

    // Order matters: earlier entries win. Keep specific words before generic ones.
    static let BUILTIN: [(String, String)] = [
        // groceries
        ("lulu", "groceries"), ("carrefour", "groceries"), ("nesto", "groceries"),
        ("spar", "groceries"), ("al meera", "groceries"), ("sultan center", "groceries"),
        ("al fair", "groceries"), ("safeer", "groceries"), ("km trading", "groceries"),
        ("mars hyper", "groceries"), ("baqala", "groceries"),
        ("hypermarket", "groceries"), ("supermarket", "groceries"), ("grocer", "groceries"),
        // food & dining
        ("talabat", "food"), ("mcdonald", "food"), ("kfc", "food"), ("burger", "food"),
        ("pizza", "food"), ("shawarma", "food"), ("starbucks", "food"), ("cafe", "food"),
        ("caffe", "food"), ("coffee", "food"), ("restaurant", "food"), ("bakery", "food"),
        ("juice", "food"), ("grill", "food"), ("krispy", "food"), ("dunkin", "food"),
        ("tim hortons", "food"), ("subway", "food"), ("domino", "food"), ("papa john", "food"),
        ("hardee", "food"), ("broasted", "food"), ("karak", "food"), ("مطعم", "food"),
        // car & service: what the car costs beyond its fuel. Before the fuel brands, since
        // a wash or a service at a fuel station is the wash or the service.
        ("car wash", "car"), ("carwash", "car"), ("car care", "car"), ("garage", "car"),
        ("tyre", "car"), ("tyres", "car"), ("tire", "car"), ("spare parts", "car"),
        ("auto parts", "car"), ("service center", "car"), ("service centre", "car"),
        ("oil change", "car"), ("غسيل سيارات", "car"), ("إطارات", "car"), ("قطع غيار", "car"),
        ("ورشة", "car"), ("صيانة سيارات", "car"),
        // public transport: buses, ferries and taxis. "bus" is three letters, so it is a
        // whole word, and "business" does not catch it.
        ("mwasalat", "publictransport"), ("otaxi", "publictransport"), ("taxi", "publictransport"),
        ("careem", "publictransport"), ("uber", "publictransport"), ("bus", "publictransport"),
        ("ferry", "publictransport"), ("metro", "publictransport"), ("مواصلات", "publictransport"),
        ("حافلة", "publictransport"),
        // transport & fuel
        ("oomco", "transport"), ("oman oil", "transport"), ("al maha", "transport"),
        ("shell", "transport"), ("petrol", "transport"), ("fuel", "transport"),
        ("parking", "transport"), ("وقود", "transport"), ("بنزين", "transport"),
        // phone & internet
        ("omantel", "bills"), ("ooredoo", "bills"), ("awasr", "bills"), ("vodafone", "bills"),
        ("renna", "bills"), ("friendi", "bills"), ("recharge", "bills"), ("internet", "bills"),
        // utilities: power and water, which used to share the "bills" bucket with telecom
        ("diam", "utilities"), ("haya water", "utilities"), ("electricity", "utilities"),
        ("utility", "utilities"), ("nama ", "utilities"), ("كهرباء", "utilities"),
        ("مياه", "utilities"),
        // A bare "invoice" is only reached once every named provider above has missed,
        // so it is already a bill nothing could identify. Utilities is the larger of
        // the two buckets it could be, and either way it is a guess worth admitting.
        ("فاتورة", "utilities"),
        // rent: no English keyword. "rent" is four letters, so it matches as a whole
        // word - safe from "parent" and "current", but not from "car rent", and a car
        // rental filed as housing is the wrong answer that looks right.
        ("إيجار", "rent"),
        // shopping
        ("amazon", "shopping"), ("noon", "shopping"), ("aliexpress", "shopping"),
        ("shein", "shopping"), ("temu", "shopping"), ("namshi", "shopping"),
        ("city centre", "shopping"), ("city center", "shopping"), ("grand mall", "shopping"),
        ("avenues", "shopping"), ("zara", "shopping"), ("h&m", "shopping"),
        ("centrepoint", "shopping"), ("sharaf dg", "shopping"), ("brands for less", "shopping"),
        // home & furniture
        ("ikea", "home"), ("furniture", "home"), ("home centre", "home"),
        ("home center", "home"), ("ace hardware", "home"), ("أثاث", "home"),
        // health
        ("pharmacy", "health"), ("clinic", "health"), ("hospital", "health"),
        ("medical", "health"), ("dental", "health"), ("optic", "health"),
        ("muscat pharmacy", "health"), ("aster", "health"), ("badr al samaa", "health"),
        ("kims", "health"), ("starcare", "health"), ("صيدلية", "health"), ("مستشفى", "health"),
        // subscriptions: the streaming services only. The storefronts below stay under
        // entertainment because they charge for one-off purchases just as often.
        ("netflix", "subscriptions"), ("spotify", "subscriptions"), ("shahid", "subscriptions"),
        ("osn", "subscriptions"), ("anghami", "subscriptions"),
        // entertainment
        ("cinema", "entertainment"), ("vox", "entertainment"), ("novo", "entertainment"),
        ("playstation", "entertainment"), ("steam", "entertainment"), ("xbox", "entertainment"),
        ("game", "entertainment"),
        ("youtube", "entertainment"), ("google play", "entertainment"), ("app store", "entertainment"),
        ("itunes", "entertainment"),
        // insurance
        ("insurance", "insurance"), ("takaful", "insurance"), ("تأمين", "insurance"),
        // charity & zakat
        ("zakat", "charity"), ("زكاة", "charity"), ("charity", "charity"),
        ("donation", "charity"), ("تبرع", "charity"), ("waqf", "charity"),
        // loan & credit repayment
        ("installment", "loan"), ("instalment", "loan"), ("loan", "loan"),
        ("emi", "loan"), ("قرض", "loan"),
        // government: deliberately thin. The obvious keyword is "visa", which is the
        // card network on a large share of these messages, so it is left well alone.
        ("municipality", "government"), ("بلدية", "government"),
        // travel
        ("oman air", "travel"), ("salamair", "travel"), ("salam air", "travel"),
        ("qatar airways", "travel"), ("emirates", "travel"), ("flydubai", "travel"),
        ("wizz", "travel"), ("airline", "travel"), ("hotel", "travel"),
        ("booking.com", "travel"), ("airbnb", "travel"), ("agoda", "travel"),
        // personal care. Sits after travel on purpose: "spa" is three letters and so
        // matches as a whole word, which a hotel spa charge would otherwise satisfy
        // before "hotel" ever got a look.
        ("salon", "personalcare"), ("barber", "personalcare"), ("spa", "personalcare"),
        ("حلاق", "personalcare"),
        // education
        ("school", "education"), ("college", "education"), ("university", "education"),
        ("udemy", "education"), ("coursera", "education"), ("tuition", "education"),
        // fees
        ("fee", "fees"), ("fees", "fees"), ("charge", "fees"), ("charges", "fees"),
        ("commission", "fees"), ("vat", "fees"), ("رسوم", "fees"),
        // cash
        ("atm", "cash"), ("cdm", "cash"), ("cash", "cash"),
        // money sent to someone else: real spending, unlike a TRANSFER between the
        // user's own accounts, which is a record type and carries no category at all
        ("transfer", "sending"), ("remit", "sending"), ("western union", "sending"),
        ("moneygram", "sending"), ("exchange", "sending"), ("تحويل", "sending"),
        ("حوالة", "sending"),
        // income
        ("salary", "salary"), ("payroll", "salary"), ("wages", "salary"), ("pension", "salary"),
        ("راتب", "salary"), ("معاش", "salary"),
        ("cashback", "cashback"), ("cash back", "cashback"), ("reward points", "cashback"),
        ("loyalty points", "cashback"),
        ("reimburse", "reimbursement"), ("expense claim", "reimbursement"),
        // The same words as the expense side above: a loan is paid out and paid back,
        // and the direction of the message is what tells the two apart. categorize
        // skips a keyword whose category sits on the other side of the ledger, so the
        // expense entries are simply passed over on an incoming message.
        ("loan", "borrowed"), ("قرض", "borrowed"),
        ("إيجار", "rental"),
    ]

    /// The built-in keywords' whole-word patterns, compiled once.
    private static let wordPatterns: [String: JRegex] = {
        var out: [String: JRegex] = [:]
        for (keyword, _) in BUILTIN where isShortAscii(keyword) {
            out[keyword] = JRegex("\\b" + JRegex.quote(keyword) + "\\b")
        }
        return out
    }()

    public static func categorize(_ direction: Direction, _ merchant: String?, _ body: String,
                                  _ rules: [UserRule], sender: String = "") -> Match {
        // The sender is part of the haystack too: "Talabat" as a sender name is often the
        // only merchant signal the message carries.
        let hay = ((merchant ?? "") + " " + sender + " " + body).lowercased()
        let wantIncome = direction == .INCOME
        for rule in rules {
            if !contains(hay, rule.pattern.lowercased()) { continue }
            // A rule must match the side of the ledger it was made on, exactly as the
            // built-ins do: the same person you pay can pay you.
            if Categories.byId(rule.categoryId).income != wantIncome { continue }
            return Match(categoryId: rule.categoryId, pattern: rule.pattern,
                         source: ParseNote("scanlog_cat_rule", [.text(rule.pattern)]))
        }
        for (keyword, categoryId) in BUILTIN {
            if !contains(hay, keyword) { continue }
            if Categories.byId(categoryId).income == wantIncome {
                return Match(categoryId: categoryId, pattern: keyword,
                             source: ParseNote("scanlog_cat_builtin", [.text(keyword)]))
            }
        }
        let fallback = wantIncome ? Categories.DEFAULT_INCOME : Categories.DEFAULT_EXPENSE
        return Match(categoryId: fallback, pattern: nil, source: ParseNote("scanlog_cat_default"))
    }

    private static func isShortAscii(_ keyword: String) -> Bool {
        keyword.kLength <= 4 && keyword.kAll { $0 >= 0x61 && $0 <= 0x7A }
    }

    // Short keywords ("fee", "vat", "atm"…) must match whole words so "coffee" or
    // "private" never trip them; longer ones can match as substrings. Only ASCII words get
    // the boundary check; Arabic keywords match as substrings, as on Android.
    private static func contains(_ hay: String, _ keyword: String) -> Bool {
        if isShortAscii(keyword) {
            let pattern = wordPatterns[keyword] ?? JRegex("\\b" + JRegex.quote(keyword) + "\\b")
            return pattern.containsMatch(in: hay)
        }
        return hay.kContains(keyword)
    }
}
