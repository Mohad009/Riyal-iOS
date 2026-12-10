import RiyalEngine
import SwiftUI

/// Settings › Changelog: what changed in each release, newest first, in the app's language
/// (Android's `ChangelogScreen`). Read from `Changelog.md` inside the app, not from GitHub
/// (`Changelog` in the engine says why), so it needs no connection.
struct ChangelogView: View {
    @Environment(\.riyal) private var colors

    private let releases: [Changelog.Release] = {
        guard let url = Bundle.main.url(forResource: "Changelog", withExtension: "md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return Changelog.releases(text)
    }()

    private var language: String { Bundle.main.preferredLocalizations.first ?? "en" }

    /// The file's "2026-12-10", read the same whatever the phone's calendar.
    private static let fileDate: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        List {
            ForEach(releases, id: \.tag) { release in
                Section {
                    ForEach(Array(Changelog.blocks(ReleaseNotes.notesIn(release.notes, language)).enumerated()),
                            id: \.offset) { _, block in
                        line(block)
                    }
                } header: {
                    header(release)
                }
            }
        }
        .navigationTitle(Text("upd_changelog"))
        .overlay {
            if releases.isEmpty {
                ContentUnavailableView { Text("upd_no_notes") }
            }
        }
    }

    private func header(_ release: Changelog.Release) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: Words.string("upd_app_version", release.tag))
            if release.tag == AppModel.version {
                Text("upd_installed_badge")
                    .riyalFont(.caption1, weight: 500)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(colors.secondaryContainer, in: .capsule)
                    .foregroundStyle(colors.onSecondaryContainer)
            }
            Spacer()
            if let day = Self.fileDate.date(from: release.date) {
                Text(verbatim: Dates.pattern("d MMM yyyy").string(from: day))
            }
        }
    }

    @ViewBuilder
    private func line(_ block: Changelog.Block) -> some View {
        switch block {
        case .title(let text):
            Text(markdown(text)).riyalFont(.title3, weight: 600)
        case .heading(let text):
            Text(markdown(text)).riyalFont(.headline, weight: 600)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: "•").foregroundStyle(colors.primary)
                Text(markdown(text))
            }
            .riyalFont(.subheadline)
        case .paragraph(let text):
            Text(markdown(text)).riyalFont(.subheadline).foregroundStyle(colors.onSurfaceVariant)
        }
    }

    /// Inline marks only (bold, links); the blocks are already cut.
    private func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}
