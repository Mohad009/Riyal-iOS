import Foundation

/// The iPhone app's changelog, read from a file that ships inside the app. Android reads
/// its releases from GitHub; this repo is private, so there is no public list to read, and
/// a changelog in the app also keeps Riyal from going online at all.
///
/// The file holds the newest release first, each starting with a line
/// `<!-- release: 0.1.0 2026-12-10 -->` and holding its notes shaped as Android's release
/// notes are (`# What's Changed`, a `##` heading per headline, `## Other stuff` bullets),
/// English first and Arabic after a `<!-- lang:ar -->` line (`ReleaseNotes.notesIn`).
public enum Changelog {

    public struct Release: Equatable, Sendable {
        public let tag: String
        /// As written in the file, "2026-12-10"; empty when it gives none.
        public let date: String
        public let notes: String
    }

    /// One piece of a release's notes, drawn as the app likes.
    public enum Block: Equatable, Sendable {
        case title(String)
        case heading(String)
        case bullet(String)
        case paragraph(String)
    }

    static let RELEASE_MARK = JRegex(#"<!--\s*release:\s*(\S+)(?:\s+(\S+))?\s*-->"#)

    /// Every release in the file, in the file's order; text before the first mark is not
    /// a release and is left out.
    public static func releases(_ text: String) -> [Release] {
        let marks = RELEASE_MARK.findAll(text)
        return marks.enumerated().map { i, m in
            let end = i + 1 < marks.count ? marks[i + 1].range.lowerBound : text.kLength
            return Release(tag: m.groupValues[1], date: m.groupValues[2],
                           notes: text.k(m.range.upperBound, end).kTrim)
        }
    }

    /// Notes cut into headings, bullets and paragraphs. Lines of one paragraph join with a
    /// space, as Markdown joins them; inline marks (`**bold**`, links) stay for the app's
    /// Markdown text to draw.
    public static func blocks(_ notes: String) -> [Block] {
        var out: [Block] = []
        var paragraph: [String] = []
        func endParagraph() {
            if !paragraph.isEmpty { out.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
        }
        for raw in notes.components(separatedBy: "\n") {
            let line = raw.kTrim
            if line.isEmpty || (line.hasPrefix("<!--") && line.hasSuffix("-->")) {
                endParagraph()
            } else if line.hasPrefix("## ") {
                endParagraph()
                out.append(.heading(String(line.dropFirst(3)).kTrim))
            } else if line.hasPrefix("# ") {
                endParagraph()
                out.append(.title(String(line.dropFirst(2)).kTrim))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                endParagraph()
                out.append(.bullet(String(line.dropFirst(2)).kTrim))
            } else {
                paragraph.append(line)
            }
        }
        endParagraph()
        return out
    }
}
