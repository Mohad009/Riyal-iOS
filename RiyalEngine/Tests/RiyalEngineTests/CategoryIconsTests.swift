import Testing
@testable import RiyalEngine

extension SharedState {
/// `CategoryIcons` and the generated `CategoryPaths`. Android has no tests for
/// `CategoryVisuals`; these are our own. Serialized: one sets the process-wide custom
/// categories.
@Suite(.serialized) struct CategoryIconsTests {

    @Test func everyKeyHasItsArtAndEveryArtAKey() {
        #expect(CategoryIcons.KEYS.count == 34)
        #expect(Set(CategoryIcons.KEYS).count == CategoryIcons.KEYS.count)
        #expect(Set(CategoryIcons.KEYS.map(CategoryIcons.drawableByKey)) == Set(CategoryPaths.all.keys))
    }

    @Test func everyIconIsDrawnInItsMaterialViewport() {
        for (name, art) in CategoryPaths.all {
            #expect(!art.layers.isEmpty, "\(name)")
            for layer in art.layers {
                #expect(layer.viewportWidth == 960 && layer.viewportHeight == 960, "\(name)")
                #expect(layer.commands.count > 3, "\(name)")
                let b = layer.bounds
                // Material Symbols sit inside their square, with a small margin.
                #expect(b.minX >= 0 && b.minY >= 0 && b.maxX <= 960 && b.maxY <= 960, "\(name)")
            }
        }
    }

    @Test func onlyTheArrowsAndTheReceiptMirror() {
        let mirrored = CategoryPaths.all.filter(\.value.mirrored).keys.sorted()
        #expect(mirrored == ["ic_cat_bills", "ic_cat_refund"])
        #expect(CategoryPaths.all["ic_cat_gift"]?.layers.count == 6)
    }

    @Test func builtInsResolveOffTheirOwnIdOrTheirAlias() {
        #expect(CategoryIcons.drawableFor("food") == "ic_cat_food")
        #expect(CategoryIcons.drawableFor("publictransport") == "ic_cat_public_transport")
        #expect(CategoryIcons.drawableFor("sending") == "ic_cat_transfer")
        #expect(CategoryIcons.drawableFor("bills") == "ic_cat_telecom")
        #expect(CategoryIcons.drawableFor("rental") == "ic_cat_rent")
        #expect(CategoryIcons.drawableFor("borrowed") == "ic_cat_loan")
        #expect(CategoryIcons.drawableFor("other") == "ic_cat_other")
        // Every built-in has art of its own, bar Other itself.
        for c in Categories.builtin where c.id != "other" {
            #expect(CategoryIcons.drawableFor(c.id) != "ic_cat_other", "\(c.id)")
        }
    }

    @Test func aCustomCategoryDrawsTheIconItChoseElseTheGenericOne() {
        Categories.setCustom([
            Category("u_coffee", "Example Coffee", icon: "food"),
            Category("u_plain", "Example Plain"),
            Category("u_lost", "Example Lost", icon: "no_such_icon"),
        ])
        defer { Categories.setCustom([]) }
        #expect(CategoryIcons.drawableFor("u_coffee") == "ic_cat_food")
        #expect(CategoryIcons.drawableFor("u_plain") == "ic_cat_other")
        #expect(CategoryIcons.drawableFor("u_lost") == "ic_cat_other")
        #expect(CategoryIcons.drawableFor("never_heard_of") == "ic_cat_other")
        #expect(CategoryIcons.drawableByKey("no_such_icon") == "ic_cat_other")
        #expect(CategoryIcons.artFor("u_coffee") == CategoryPaths.all["ic_cat_food"])
    }
}
}
