import Foundation
import Testing
@testable import RiyalEngine

/// The Kotlin `Regex` shim: offsets are UTF-16, as in the Kotlin code being ported.
@Suite struct JRegexTests {
    @Test func findGivesUTF16Offsets() {
        let s = "تم خصم OMR 1.250 🎉 at Example Cafe"
        let m = JRegex("OMR ([0-9.]+)").find(s)!
        #expect(m.first == 7)
        #expect(m.groupValues == ["OMR 1.250", "1.250"])
        #expect(s.k(m.first, m.endExclusive) == "OMR 1.250")
        let after = JRegex("at (\\w+)").find(s)!
        #expect(after.first == s.utf16.count - "at Example Cafe".utf16.count)
    }

    @Test func findFromAStartIndex() {
        let r = JRegex("a")
        #expect(r.find("banana", 2)?.first == 3)
        #expect(r.find("banana", 6) == nil)
        #expect(r.findAll("banana").map(\.first) == [1, 3, 5])
    }

    @Test func unmatchedGroupsAreEmptyStrings() {
        let m = JRegex("(a)|(b)").find("b")!
        #expect(m.groupValues == ["b", "", "b"])
        #expect(m.group(1) == nil)
        #expect(m.group(2) == "b")
    }

    @Test func matchesNeedsTheWholeInput() {
        let r = JRegex("a|ab")
        #expect(r.matches("ab"))
        #expect(!r.matches("abc"))
        #expect(JRegex("[0-9]+").matches("123"))
        #expect(!JRegex("[0-9]+").matches("123a"))
    }

    @Test func replaceWithGroupsAndClosures() {
        #expect(JRegex("(\\d+)").replace("a1b22", "<$1>") == "a<1>b<22>")
        #expect(JRegex("\\d+").replace("a1b22") { String($0.value.count) } == "a1b2")
        #expect(JRegex("\\d").replaceFirst("a1b2", "#") == "a#b2")
    }

    @Test func splitKeepsEmptyPieces() {
        #expect(JRegex(",").split("a,,b,") == ["a", "", "b", ""])
    }

    @Test func icuDigitsAndSpacesAreUnicodeAsOnAndroidPhones() {
        #expect(JRegex("\\d+").matches("١٢٣"))
        #expect(JRegex("a\\sb").matches("a\u{00A0}b"))
    }

    @Test func ignoreCaseCoversArabicAndLatin() {
        #expect(JRegex("omr", ignoreCase: true).containsMatch(in: "Paid OMR 5"))
    }

    @Test func kotlinStringOperations() {
        let s = "ab🎉cd"
        #expect(s.kLength == 6)
        #expect(s.k(2, 4) == "🎉")
        #expect(s.kIndexOf("cd") == 4)
        #expect(s.kIndexOf("x") == -1)
        #expect("abcabc".kLastIndexOf("bc") == 4)
        #expect("ABC".kIndexOf("bc", ignoreCase: true) == 1)
        #expect(" \u{00A0}x\t".kTrim == "x")
        #expect("\u{2003} \n".kIsBlank)
    }
}
