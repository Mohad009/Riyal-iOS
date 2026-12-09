import Foundation

/// A release's notes in one language. Ported from Android's `Updates.Release.notesIn`:
/// the body carries English first and each other language after a `<!-- lang:ar -->`
/// line, which GitHub's page does not show. A release with no such part shows English.
public enum ReleaseNotes {

    /// `<!-- lang:ar -->`: where a release's notes switch to another language.
    static let LANGUAGE_MARK = JRegex(#"<!--\s*lang:\s*([A-Za-z-]+)\s*-->"#)

    public static func notesIn(_ notes: String, _ language: String) -> String {
        let marks = LANGUAGE_MARK.findAll(notes)
        guard let firstMark = marks.first else { return notes }
        let english = notes.k(0, firstMark.range.lowerBound).kTrim
        for (i, m) in marks.enumerated() where m.groupValues[1].lowercased() == language.lowercased() {
            let end = i + 1 < marks.count ? marks[i + 1].range.lowerBound : notes.kLength
            let part = notes.k(m.range.upperBound, end).kTrim
            if !part.kIsBlank { return part }
        }
        return english
    }
}
