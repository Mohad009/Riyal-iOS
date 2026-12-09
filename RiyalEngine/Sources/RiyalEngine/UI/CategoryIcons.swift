/// One category icon: Android's vector drawable as paths, each filled on its own.
public struct CategoryArt: Hashable, Sendable {
    /// Drawn mirrored in right-to-left layouts (Android's `autoMirrored`).
    public let mirrored: Bool
    public let layers: [VectorPath]

    public init(mirrored: Bool, layers: [VectorPath]) {
        self.mirrored = mirrored
        self.layers = layers
    }
}

/// Port of the pure half of `ui/compose/CategoryVisuals.kt`: which art each category
/// shows. Every category gets an official Material Symbols icon (rounded, filled); the app
/// draws it on a circle of the category's own colour.
public enum CategoryIcons {

    /// Icon key → drawable. The key names the *art*, not a category, which is what lets
    /// two categories share one drawable and what a custom category keeps in
    /// `Category.icon`. In the order the picker shows them.
    static let BY_KEY: [(key: String, drawable: String)] = [
        ("food", "ic_cat_food"),
        ("groceries", "ic_cat_groceries"),
        ("transport", "ic_cat_transport"),
        ("car", "ic_cat_car"),
        ("publictransport", "ic_cat_public_transport"),
        ("telecom", "ic_cat_telecom"),
        ("bills", "ic_cat_bills"),
        ("utilities", "ic_cat_utilities"),
        ("rent", "ic_cat_rent"),
        ("home", "ic_cat_home"),
        ("shopping", "ic_cat_shopping"),
        ("health", "ic_cat_health"),
        ("personalcare", "ic_cat_personalcare"),
        ("entertainment", "ic_cat_entertainment"),
        ("subscriptions", "ic_cat_subscriptions"),
        ("travel", "ic_cat_travel"),
        ("education", "ic_cat_education"),
        ("insurance", "ic_cat_insurance"),
        ("loan", "ic_cat_loan"),
        ("charity", "ic_cat_charity"),
        ("giving", "ic_cat_giving"),
        ("government", "ic_cat_government"),
        ("fees", "ic_cat_fees"),
        ("cash", "ic_cat_cash"),
        ("transfer", "ic_cat_transfer"),
        ("salary", "ic_cat_salary"),
        ("business", "ic_cat_business"),
        ("investment", "ic_cat_investment"),
        ("reimbursement", "ic_cat_reimbursement"),
        ("cashback", "ic_cat_cashback"),
        ("refund", "ic_cat_refund"),
        ("gift", "ic_cat_gift"),
        ("income", "ic_cat_income"),
        ("other", "ic_cat_other"),
    ]

    private static let drawables: [String: String] = Dictionary(uniqueKeysWithValues: BY_KEY.map { ($0.key, $0.drawable) })

    /// Built-in categories whose id is not its own icon key. Sharing is deliberate: "rent"
    /// and "rental" (and "loan"/"borrowed") sit on opposite sides of the ledger, so they
    /// are never offered in the same picker. "bills" narrowed to telecom when utilities
    /// moved out, so it points at the router rather than the receipt it used to carry.
    static let ALIAS: [String: String] = [
        "sending": "transfer",
        "bills": "telecom",
        "rental": "rent",
        "borrowed": "loan",
    ]

    /// Every icon a custom category may choose, in the order the picker shows them.
    public static let KEYS: [String] = BY_KEY.map(\.key)

    /// The drawable for a category id: built-ins resolve straight off their own id, and a
    /// user category falls through to whichever icon it was given. An unrecognised id, or
    /// a user category with no icon chosen, gets the generic one.
    public static func drawableFor(_ id: String) -> String {
        drawables[ALIAS[id] ?? id] ?? drawables[Categories.byId(id).icon] ?? "ic_cat_other"
    }

    public static func drawableByKey(_ key: String) -> String { drawables[key] ?? "ic_cat_other" }

    /// The art for a category id.
    public static func artFor(_ id: String) -> CategoryArt { CategoryPaths.all[drawableFor(id)]! }

    /// The art for an icon key (the custom-category picker).
    public static func artByKey(_ key: String) -> CategoryArt { CategoryPaths.all[drawableByKey(key)]! }
}
