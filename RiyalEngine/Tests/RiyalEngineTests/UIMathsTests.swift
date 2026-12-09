import Testing
import Foundation
@testable import RiyalEngine

private func argb(_ v: UInt32) -> Int32 { Int32(bitPattern: v) }
private func hex(_ c: Int32) -> String { String(format: "%08X", UInt32(bitPattern: c)) }

/// ContrastTest.kt, translated.
@Suite struct ContrastTests {

    // The fallback schemes' cards (surfaceContainerHighest), light and dark.
    let lightCard = argb(0xFFE9_E1D4)
    let darkCard = argb(0xFF38_342B)

    var everyColour: [Int32] { Categories.builtin.map { Categories.colorFor($0.id) } + Categories.PALETTE }

    @Test func theWCAGRatioOfBlackOnWhiteIs21AndOfAColourOnItself1() {
        #expect(abs(Contrast.contrast(argb(0xFF00_0000), argb(0xFFFF_FFFF)) - 21.0) < 0.01)
        #expect(abs(Contrast.contrast(lightCard, lightCard) - 1.0) < 0.0001)
    }

    @Test func everyCategoryColourStandsOutOnTheCardsOfBothThemes() {
        for card in [lightCard, darkCard] {
            for colour in everyColour {
                let shown = Contrast.legibleOn(colour, card, Contrast.GRAPHIC_CONTRAST)
                #expect(Contrast.contrast(shown, card) >= Contrast.GRAPHIC_CONTRAST, "\(hex(shown)) on \(hex(card))")
                // The icon on its own badge still reads, and the circle is still a tint of
                // the card rather than a blot.
                let (circle, icon) = Contrast.badgeColours(colour, card)
                #expect(Contrast.contrast(icon, circle) >= 3.0, "\(hex(icon)) on its badge \(hex(circle))")
                #expect(Contrast.contrast(circle, card) < 1.6)
            }
        }
    }

    @Test func aColourThatAlreadyStandsOutIsLeftAlone() {
        let deep = argb(0xFF45_5A64)
        #expect(Contrast.legibleOn(deep, lightCard, Contrast.GRAPHIC_CONTRAST) == deep)
    }

    @Test func theShiftKeepsTheHueAmberStaysAmberOnlyDarker() {
        let shown = UInt32(bitPattern: Contrast.legibleOn(argb(0xFFFF_B300), lightCard, Contrast.GRAPHIC_CONTRAST))
        let r = (shown >> 16) & 0xFF, g = (shown >> 8) & 0xFF, b = shown & 0xFF
        #expect(r > g && g > b, "still more red than green, more green than blue: \(String(format: "%08X", shown))")
        #expect(Contrast.contrast(Int32(bitPattern: shown), lightCard) < Contrast.GRAPHIC_CONTRAST + 1.0)
    }

    @Test func moneyGreenIsTextLegibleOnLightAndDarkCards() {
        let t = Contrast.TEXT_CONTRAST
        #expect(Contrast.contrast(Contrast.legibleOn(argb(0xFF2E_7D32), lightCard, t), lightCard) >= t)
        #expect(Contrast.contrast(Contrast.legibleOn(argb(0xFF81_C784), darkCard, t), darkCard) >= t)
    }

    @Test func aTickIsDrawnInWhicheverOfBlackAndWhiteReadsBetterOnItsFill() {
        #expect(Contrast.inkOn(argb(0xFFFF_E082)) == argb(0xFF00_0000))
        #expect(Contrast.inkOn(argb(0xFF45_5A64)) == argb(0xFFFF_FFFF))
    }
}

/// WheelAnglesTest.kt, translated.
@Suite struct WheelAnglesTests {

    func expectFullCircle(_ angles: [Float]) { #expect(abs(angles.reduce(0, +) - 360) < 0.05) }

    @Test func sharesLargeEnoughToDrawAreLeftAsTheyAre() {
        let angles = wheelAngles([0.5, 0.3, 0.2], minDegrees: 12)
        #expect(abs(angles[0] - 180) < 0.01)
        #expect(abs(angles[1] - 108) < 0.01)
        #expect(abs(angles[2] - 72) < 0.01)
    }

    @Test func aTinyCategoryStillGetsAnArcOfItsOwn() {
        // 0.5% of a month is under two degrees, narrower than the round end of a stroke.
        let angles = wheelAngles([0.7, 0.295, 0.005], minDegrees: 12)
        #expect(abs(angles[2] - 12) < 0.01)
        expectFullCircle(angles)
        // The big slices pay for it in proportion, so their order is unchanged.
        #expect(angles[0] > angles[1])
    }

    @Test func severalSmallCategoriesNeverOverlap() {
        let angles = wheelAngles([0.80] + [Float](repeating: 0.02, count: 10), minDegrees: 12)
        expectFullCircle(angles)
        #expect(angles.allSatisfy { $0 >= 12 - 0.01 })
    }

    @Test func tooManyCategoriesToFitShareTheCircleEvenly() {
        let angles = wheelAngles([Float](repeating: 0.025, count: 40), minDegrees: 12)
        #expect(angles.allSatisfy { abs($0 - 9) < 0.01 })
    }

    @Test func nothingToDrawIsNothing() {
        #expect(wheelAngles([], minDegrees: 12) == [])
    }
}

/// TxnSortTest.kt, translated. "Biggest out" is asked when someone wants to know where the
/// money went, so the answer must not be led by income that happens to be larger.
@Suite struct TxnSortTests {

    func txn(_ id: String, _ amount: Int64, _ type: TxnType, at: Int64 = 0) -> Txn {
        Txn(id: id, atMillis: at, amountMinor: amount, currency: "OMR", type: type,
            fromAccountId: type == .INCOME ? nil : "acc_a", toAccountId: type == .INCOME ? "acc_a" : nil,
            merchant: nil, sender: "BankMuscat", body: "t", categoryId: "other", categorySource: "auto", confidence: 100)
    }

    var data: [Txn] {
        [txn("salary", 900_000, .INCOME, at: 30), txn("rent", 400_000, .EXPENSE, at: 10),
         txn("coffee", 1_500, .EXPENSE, at: 20), txn("gift", 50_000, .INCOME, at: 40)]
    }

    @Test func biggestOutRanksSpendingFirstLargestFirst() {
        #expect(Array(TxnSort.BIGGEST_OUT.applyTo(data).map(\.id).prefix(2)) == ["rent", "coffee"])
    }

    @Test func biggestInRanksIncomeFirstLargestFirst() {
        #expect(Array(TxnSort.BIGGEST_IN.applyTo(data).map(\.id).prefix(2)) == ["salary", "gift"])
    }

    @Test func everyRecordSurvivesAReSort() {
        for order in TxnSort.allCases {
            #expect(order.applyTo(data).count == data.count)
            #expect(Set(order.applyTo(data).map(\.id)) == Set(data.map(\.id)))
        }
    }

    @Test func dateOrdersAreOppositesOfEachOther() {
        #expect(TxnSort.NEWEST.applyTo(data).map(\.id) == TxnSort.OLDEST.applyTo(data).map(\.id).reversed())
    }
}

/// ReleaseNotesLanguageTest.kt, translated. A release body carries English first and each
/// other language after `<!-- lang:xx -->`.
@Suite struct ReleaseNotesLanguageTests {

    let both = "# What's Changed\n- A fix\n\n<!-- lang:ar -->\n# ما الجديد\n- إصلاح"

    @Test func theAppInArabicShowsTheArabicPart() {
        #expect(ReleaseNotes.notesIn(both, "ar") == "# ما الجديد\n- إصلاح")
    }

    @Test func theAppInEnglishShowsTheEnglishPartWithoutTheMarker() {
        #expect(ReleaseNotes.notesIn(both, "en") == "# What's Changed\n- A fix")
    }

    @Test func aLanguageTheReleaseWasNotWrittenInShowsEnglish() {
        #expect(ReleaseNotes.notesIn(both, "fr") == "# What's Changed\n- A fix")
    }

    @Test func aReleaseWrittenOnlyInEnglishShowsItInEveryLanguage() {
        let english = "# What's Changed\n- A fix"
        #expect(ReleaseNotes.notesIn(english, "ar") == english)
    }

    @Test func anEmptyArabicPartFallsBackToEnglish() {
        #expect(ReleaseNotes.notesIn("# What's Changed\n- A fix\n<!-- lang:ar -->\n  ", "ar") == "# What's Changed\n- A fix")
    }

    @Test func partsInSeveralLanguagesEachEndWhereTheNextBegins() {
        let three = "English\n<!-- lang:ar -->\nعربي\n<!--lang: fr-->\nFrançais"
        #expect(ReleaseNotes.notesIn(three, "ar") == "عربي")
        #expect(ReleaseNotes.notesIn(three, "fr") == "Français")
    }
}

/// The colour schemes copied from Android's Theme.kt: what is drawn on a colour reads on it.
@Suite struct PaletteTests {

    func pairs(_ p: Palette) -> [(String, Int32, Int32)] {
        [("primary", p.onPrimary, p.primary), ("primaryContainer", p.onPrimaryContainer, p.primaryContainer),
         ("secondary", p.onSecondary, p.secondary), ("secondaryContainer", p.onSecondaryContainer, p.secondaryContainer),
         ("tertiary", p.onTertiary, p.tertiary), ("tertiaryContainer", p.onTertiaryContainer, p.tertiaryContainer),
         ("background", p.onBackground, p.background), ("surface", p.onSurface, p.surface),
         ("surfaceVariant", p.onSurfaceVariant, p.surfaceVariant), ("card", p.onSurface, p.surfaceContainerHighest),
         ("inverseSurface", p.inverseOnSurface, p.inverseSurface),
         ("error", p.onError, p.error), ("errorContainer", p.onErrorContainer, p.errorContainer),
         ("successContainer", p.onSuccessContainer, p.successContainer)]
    }

    @Test func everyOnColourIsTextLegibleOnItsColourInBothThemes() {
        for (name, palette) in [("light", Palette.light), ("dark", Palette.dark)] {
            for (role, ink, fill) in pairs(palette) {
                let ratio = Contrast.contrast(ink, fill)
                #expect(ratio >= Contrast.TEXT_CONTRAST, "\(name) \(role): \(ratio)")
            }
        }
    }

    @Test func theCardsAreTheOnesContrastWasTunedOn() {
        #expect(Palette.light.surfaceContainerHighest == Int32(bitPattern: 0xFFE9_E1D4))
        #expect(Palette.dark.surfaceContainerHighest == Int32(bitPattern: 0xFF38_342B))
    }

    @Test func moneyGreenIsMadeLegibleOnTheCardsOfItsOwnTheme() {
        for p in [Palette.light, Palette.dark] {
            let shown = Contrast.legibleOn(p.success, p.surfaceContainerHighest, Contrast.TEXT_CONTRAST)
            #expect(Contrast.contrast(shown, p.surfaceContainerHighest) >= Contrast.TEXT_CONTRAST)
        }
    }
}
