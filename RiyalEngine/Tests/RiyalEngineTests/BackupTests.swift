import Testing
import Foundation
@testable import RiyalEngine

/// BackupTest.kt, translated: backups made of parts, and bringing them in beside what is
/// already here. Made-up data.
@Suite struct BackupTests {
    typealias Part = Backup.Part

    let store = """
        {"v":2,
         "txns":[{"id":"t1","at":1,"amt":4500,"cur":"OMR","type":"EXPENSE","sen":"BankMuscat",
                  "body":"purchase of OMR 4.500 at SPAR","mer":"SPAR","cat":"u_coffee",
                  "src":"builtin","conf":80,"man":false}],
         "reviews":[{"id":"r1","at":2,"sen":"NBO","body":"something unreadable",
                     "reason":"no_amount","state":"open"}],
         "muted":[{"t":"old key","sen":"NBO","sample":"OTP is 123456","at":3}],
         "templates":[{"key":"k","sen":"NBO","n":1,"sid":"s","body":"Balance is OMR 1.000","at":4}],
         "accounts":[{"id":"acc_1","name":"","bank":"Bank Muscat","last4":"0019"}],
         "categories":[{"id":"u_coffee","name":"Coffee","income":false,"color":0,"icon":""}],
         "rules":[{"p":"spar","c":"u_coffee"}],
         "askEachTime":["ahmed"],
         "skeleton":3,
         "labels":{"nbo|balance is ¤":{"k":"NONE","at":5}},
         "budgets":[{"id":"bp_1","label":"May","start":100,"end":200,"lines":{"u_coffee":5000}}]}
        """

    var settings: JSONObject {
        JSONObject()
            .put(Backup.IGNORED_SENDERS, JSONArray(strings: ["COLLEGE"]))
            .put(Backup.ADDED_SENDERS, JSONArray(strings: ["WalletCo"]))
            .put(Backup.BUDGETS_ON, true)
    }

    let builtIn = [Category("food", "Food"), Category("salary", "Salary", income: true)]

    func written(_ parts: Set<Part>, messages: Bool = true) throws -> JSONObject {
        try JSONObject(try Backup.write(store, settings, parts, includeMessages: messages))
    }

    func strings(_ a: JSONArray) throws -> [String] { try (0..<a.length).map { try a.getString($0) } }

    // ── writing ──

    @Test func aBackupHoldsOnlyThePartsChosen() throws {
        let out = try written([.CATEGORIES, .RULES])
        #expect(out.has("categories") && out.has("rules") && out.has("askEachTime"))
        #expect(!(out.has("txns") || out.has("accounts") || out.has("budgets") || out.has("labels")))
        #expect(try out.getInt("v") == 2)
        #expect(try strings(try out.getJSONArray("parts")) == ["categories", "rules"])
    }

    @Test func listsAndBudgetsCarryTheSettingsThatBelongToThem() throws {
        let out = try written([.LISTS, .BUDGETS])
        #expect(try out.getJSONArray(Backup.IGNORED_SENDERS).getString(0) == "COLLEGE")
        #expect(try out.getJSONArray(Backup.ADDED_SENDERS).getString(0) == "WalletCo")
        #expect(try out.getBoolean(Backup.BUDGETS_ON))
        #expect(try out.getInt("skeleton") == 3)
    }

    @Test func withoutMessagesEveryTextIsBlankedButKeptAsAKey() throws {
        let out = try written(Set(Part.allCases), messages: false)
        #expect(try out.getJSONArray("txns").getJSONObject(0).getString("body") == "")
        #expect(try out.getJSONArray("reviews").getJSONObject(0).getString("body") == "")
        #expect(try out.getJSONArray("muted").getJSONObject(0).getString("sample") == "")
        #expect(try out.getJSONArray("templates").getJSONObject(0).getString("body") == "")
        #expect(try out.getJSONArray("txns").getJSONObject(0).getString("mer") == "SPAR")
        #expect(try !Backup.hasMessages(out.description))
        #expect(try Backup.hasMessages(try written(Set(Part.allCases)).description))
    }

    @Test func whatABackupHoldsIsThePartsItWasSavedWithCounted() throws {
        #expect(try Backup.contents(try written([.CATEGORIES, .BUDGETS]).description) == [.CATEGORIES: 1, .BUDGETS: 1])
    }

    @Test func aBackupSavedBeforePartsHoldsEveryPartWithAnythingInIt() throws {
        let old = #"{"v":2,"txns":[{"id":"t1"}],"categories":[],"rules":[{"p":"x","c":"food"}],"labels":{},"muted":[],"budgets":[]}"#
        #expect(try Backup.contents(old) == [.RECORDS: 1, .RULES: 1])
        #expect(try Backup.versionOf(old) == 2)
        #expect(try Backup.versionOf(#"{"txns":[]}"#) == 0)
    }

    // ── bringing in ──

    func mine() throws -> JSONObject {
        try JSONObject("""
            {"v":2,
             "txns":[{"id":"m1","sen":"BankMuscat","body":"mine","cat":"food"}],
             "categories":[{"id":"u_coffee","name":"Tea","income":false,"color":0,"icon":""},
                           {"id":"u_kids","name":"Kids","income":false,"color":0,"icon":""}],
             "rules":[{"p":"spar","c":"food"}],
             "askEachTime":[],
             "labels":{},
             "muted":[],
             "budgets":[{"id":"bp_1","label":"May","start":100,"end":200,"lines":{"food":1000}}],
             "ignoredSenders":["WalletCo"],
             "addedSenders":[]}
            """)
    }

    func names(_ a: JSONArray, _ key: String = "name") throws -> [String] {
        try (0..<a.length).map { try a.getJSONObject($0).getString(key) }
    }

    @Test func aCategoryOfTheSameNameIsTheOneAlreadyHereBuiltInOrMade() throws {
        let friend = try JSONObject("""
            {"v":2,"categories":[
             {"id":"u_kids","name":"kids","income":false},
             {"id":"u_food","name":"Food","income":false},
             {"id":"u_coffee","name":"Coffee","income":false},
             {"id":"u_gym","name":"Gym","income":false}]}
            """)
        let cats = try Backup.merge(try mine(), friend, [.CATEGORIES], builtIn).getJSONArray("categories")
        #expect(try names(cats) == ["Tea", "Kids", "Coffee", "Gym"])
        #expect(try cats.getJSONObject(2).getString("id") == "u_coffee_2")
    }

    @Test func learnedCategoriesBringTheirCategoriesAndOursWinOnAName() throws {
        let friend = try JSONObject("""
            {"v":2,
             "categories":[{"id":"u_gym","name":"Gym","income":false},{"id":"u_spare","name":"Spare","income":false}],
             "rules":[{"p":"spar","c":"u_gym"},{"p":"fitness world","c":"u_gym"},{"p":"nowhere","c":"u_lost"}],
             "askEachTime":["ahmed","spar"]}
            """)
        let merged = Backup.merge(try mine(), friend, [.RULES], builtIn)
        let rules = try merged.getJSONArray("rules")
        let pairs = try (0..<rules.length).map { i -> String in
            let r = try rules.getJSONObject(i)
            return try r.getString("p") + "=" + r.getString("c")
        }
        #expect(pairs == ["spar=food", "fitness world=u_gym"])
        #expect(try names(try merged.getJSONArray("categories")) == ["Tea", "Kids", "Gym"])
        #expect(try strings(try merged.getJSONArray("askEachTime")) == ["ahmed"])
    }

    @Test func mergedPlacesComeWithTheLearnedCategoriesAndANameMergedHereStaysHere() throws {
        let here = try mine().put("placeGroups", try JSONArray(json:
            #"[{"id":"merged:a","n":"Example Oil","m":["example oil - north","example oil - south"]}]"#))
        let friend = try JSONObject("""
            {"v":2,"placeGroups":[
             {"id":"merged:b","n":"Sample Mart","m":["sample mart 1","sample mart 2"]},
             {"id":"merged:c","n":"Oil","m":["example oil - south","example oil - east"]}]}
            """)
        let groups = try Backup.merge(here, friend, [.RULES], builtIn).getJSONArray("placeGroups")
        #expect(try names(groups, "n") == ["Example Oil", "Sample Mart"])
    }

    @Test func listsAddWhatIsMissingWithoutCrossingWhatIsHere() throws {
        let friend = try JSONObject("""
            {"v":2,"skeleton":3,
             "labels":{"nbo|balance is ¤":{"k":"NONE","at":5}},
             "muted":[{"t":"stale","sen":"NBO","sample":"Your OTP is 4821","at":6}],
             "ignoredSenders":["Telco","walletco"],
             "addedSenders":["WALLETCO","College"]}
            """)
        let merged = Backup.merge(try mine(), friend, [.LISTS], builtIn)
        #expect(try merged.getJSONObject("labels").getJSONObject("nbo|balance is ¤").getString("k") == "NONE")
        #expect(try merged.getJSONArray("muted").getJSONObject(0).getString("t") == Skeleton.of("NBO", "Your OTP is 4821"))
        #expect(try strings(try merged.getJSONArray(Backup.IGNORED_SENDERS)) == ["WalletCo", "Telco"])
        #expect(try strings(try merged.getJSONArray(Backup.ADDED_SENDERS)) == ["College"])
    }

    @Test func labelsFromTheFingerprintBeforeAreCarriedOverThroughTheMessagesHere() throws {
        let shop = "Card of a/c 0123XXXXXXXX0045 used for OMR 1.250 at Some Cafe Oman on 05 MAY 2026 10:15. Avl Bal OMR 2.500."
        let here = try mine().put("txns", JSONArray().put(
            JSONObject().put("id", "m1").put("sen", "bank muscat").put("body", shop).put("cat", "food")))
        let friend = try JSONObject(#"{"v":2,"skeleton":2,"labels":{}}"#)
        try friend.getJSONObject("labels").put(Skeleton.legacyOf("bank muscat", shop), JSONObject().put("k", "OUT").put("at", 9))
        let merged = Backup.merge(here, friend, [.LISTS], builtIn)
        #expect(try merged.getJSONObject("labels").getJSONObject(Skeleton.of("bank muscat", shop)).getString("k") == "OUT")
    }

    @Test func budgetsForNewDatesComeInWithTheirCategories() throws {
        let friend = try JSONObject("""
            {"v":2,
             "categories":[{"id":"u_gym","name":"Gym","income":false}],
             "budgets":[{"id":"bp_1","label":"May","start":100,"end":200,"lines":{"food":9}},
                        {"id":"bp_1","label":"June","start":200,"end":300,"lines":{"u_gym":7000,"u_lost":5}}],
             "budgetsOn":true}
            """)
        let merged = Backup.merge(try mine().put(Backup.BUDGETS_ON, false), friend, [.BUDGETS], builtIn)
        let budgets = try merged.getJSONArray("budgets")
        #expect(budgets.length == 2)
        #expect(try budgets.getJSONObject(0).getJSONObject("lines").getLong("food") == 1000)
        let june = try budgets.getJSONObject(1)
        #expect(try june.getString("id") == "bp_1_2")
        #expect(try june.getJSONObject("lines").getLong("u_gym") == 7000)
        #expect(try !june.getJSONObject("lines").has("u_lost"))
        #expect(try merged.getBoolean(Backup.BUDGETS_ON))
    }

    @Test func goalsComeWithTheBudgetsAndOneAlreadyHereStays() throws {
        let friend = try JSONObject("""
            {"v":2,
             "goals":[{"id":"goal_a","name":"Their car","target":9000000,"cur":"OMR","start":0,"since":1},
                      {"id":"goal_b","name":"A trip","target":800000,"cur":"OMR","start":0,"since":1}],
             "goalsOn":true}
            """)
        let here = try mine().put("goals", JSONArray().put(
            JSONObject().put("id", "goal_a").put("name", "My car").put("target", 5000000).put("cur", "OMR")))
        let merged = Backup.merge(here, friend, [.BUDGETS], builtIn)
        #expect(try names(try merged.getJSONArray("goals")) == ["My car", "A trip"])
        #expect(try merged.getBoolean(Backup.GOALS_ON))
        let saved = #"{"v":2,"parts":["budgets"],"budgets":[{"id":"bp"}],"goals":[{"id":"g"},{"id":"h"}]}"#
        #expect(try Backup.contents(saved) == [.BUDGETS: 3])
    }

    @Test func subscriptionsComeWithTheBudgetsAndOneHereStays() throws {
        let friend = try JSONObject("""
            {"v":2,
             "subscriptions":[{"id":"sub_a","name":"Theirs","amt":1000,"cur":"OMR","every":"month","renews":1,"remind":3},
                              {"id":"sub_b","name":"Same shop","amt":4500,"cur":"OMR","every":"month","renews":1,
                               "remind":3,"shop":"EXAMPLE STREAM"},
                              {"id":"sub_c","name":"Coffee club","amt":2000,"cur":"OMR","every":"week","renews":1,
                               "remind":1,"cat":"u_coffee"}],
             "notSubscriptions":["zeta trading"]}
            """)
        let here = try mine()
            .put("subscriptions", JSONArray()
                .put(JSONObject().put("id", "sub_a").put("name", "Mine"))
                .put(JSONObject().put("id", "sub_x").put("name", "Stream").put("shop", "Example Stream")))
            .put("notSubscriptions", JSONArray(strings: ["other shop"]))
        let merged = Backup.merge(here, friend, [.BUDGETS], builtIn)
        let subs = try merged.getJSONArray("subscriptions")
        #expect(try names(subs) == ["Mine", "Stream", "Coffee club"])
        #expect(try subs.getJSONObject(2).getString("cat") == "u_coffee")
        #expect(try Store.strings(merged.getJSONArray("notSubscriptions")) == ["other shop", "zeta trading"])
        let saved = #"{"v":2,"parts":["budgets"],"subscriptions":[{"id":"s"}],"goals":[{"id":"g"}]}"#
        #expect(try Backup.contents(saved) == [.BUDGETS: 2])
    }

    @Test func aBackupWithoutSubscriptionsLeavesTheseAlone() throws {
        let here = try mine().put("subscriptions", JSONArray().put(JSONObject().put("id", "sub_a").put("name", "Mine")))
        let merged = Backup.merge(here, try JSONObject(#"{"v":2,"goals":[]}"#), [.BUDGETS], builtIn)
        #expect(try names(try merged.getJSONArray("subscriptions")) == ["Mine"])
        let none = Backup.merge(try mine(), try JSONObject(#"{"v":2}"#), [.BUDGETS], builtIn)
        #expect(!none.has("subscriptions") && !none.has("notSubscriptions"))
        let written = try JSONObject(try Backup.write(#"{"v":2,"subscriptions":[{"id":"s"}]}"#, JSONObject(), [.BUDGETS],
                                                       includeMessages: true))
        #expect(try written.getJSONArray("subscriptions").length == 1)
    }

    @Test func recordsReplaceTheseFiledUnderTheCategoriesTheyCameWith() throws {
        let merged = Backup.merge(try mine(), try JSONObject(store), [.RECORDS], builtIn)
        let txn = try merged.getJSONArray("txns").getJSONObject(0)
        #expect(try txn.getString("id") == "t1")
        #expect(try merged.getJSONArray("txns").length == 1)
        #expect(try txn.getString("cat") == "u_coffee_2")
        #expect(try merged.getJSONArray("accounts").getJSONObject(0).getString("id") == "acc_1")
        #expect(try merged.getJSONArray("rules").getJSONObject(0).getString("c") == "food")
    }
}

/// org.json's behaviour where the store and backups lean on it.
@Suite struct JSONTests {
    @Test func keysKeepTheirOrderAndAReplacedKeyKeepsItsPlace() throws {
        let o = JSONObject().put("b", 1).put("a", 2).put("b", 3)
        #expect(o.description == #"{"b":3,"a":2}"#)
        #expect(try JSONObject(o.description).keys == ["b", "a"])
    }

    @Test func wholeNumbersStayWholeAndGettersCoerceAsAndroidDoes() throws {
        let o = try JSONObject(#"{"n":1800000000000,"d":1.5,"s":"12","z":null,"w":2.0}"#)
        #expect(try o.getLong("n") == 1_800_000_000_000)
        #expect(try o.getLong("d") == 1)
        #expect(try o.getLong("s") == 12)
        #expect(o.optString("z") == "null")
        #expect(o.isNull("z") && o.has("z") && !o.has("missing"))
        #expect(o.optString("n") == "1800000000000")
        #expect(o.optString("missing", "x") == "x")
        #expect(JSONObject().put("w", 2.0).description == #"{"w":2}"#)
    }

    @Test func textSurvivesARoundTrip() throws {
        let text = "تم خصم 1.000 \"OMR\" a/b\\c\n\t\u{1}"
        let back = try JSONObject(JSONObject().put("t", text).description)
        #expect(try back.getString("t") == text)
        #expect(JSONObject().put("t", "a/b").description == #"{"t":"a\/b"}"#)
    }

    @Test func arraysAndObjectsAreShared() throws {
        let root = JSONObject()
        let list = JSONArray()
        root.put("l", list)
        list.put("x")
        #expect(root.description == #"{"l":["x"]}"#)
        let copy = root.copy()
        list.put("y")
        #expect(copy.description == #"{"l":["x"]}"#)
    }

    @Test func badTextThrows() {
        #expect(throws: (any Error).self) { try JSONObject("{\"a\":") }
        #expect(throws: (any Error).self) { try JSONObject("[1]") }
    }
}
