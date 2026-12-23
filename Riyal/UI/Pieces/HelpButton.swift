import SwiftUI

/// A page's "what is this?" (Android's `HelpAction`): a toolbar button that explains the page
/// in an alert. `title` and `text` are string keys.
struct HelpButton: View {
    let title: String
    let text: String

    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Label { Text(verbatim: Words.string("help_about", Words.string(title))) } icon: {
                Image(systemName: "questionmark")
            }
        }
        .barInk()
        .alert(Text(verbatim: Words.string(title)), isPresented: $open) {
            Button(role: .cancel) {} label: { Text("action_got_it") }
        } message: {
            Text(verbatim: Words.string(text))
        }
    }
}

/// How far through a pile this visit has got (Review's messages, the records waiting for a
/// category), as a bar that fills as the cards go, and under it what is done and what is
/// left; green once nothing is (Android's `SiftBar`). The page's first row: pinned over
/// the list with its own bar it hid the page's large title (M17). The page keeps what
/// it has seen (`seen`, every id ever waiting on this visit), so a row that scrolls away
/// never forgets it.
struct SiftBar: View {
    /// What is still to answer, by id.
    let waiting: Set<String>
    /// Everything seen waiting on this visit.
    let seen: Set<String>

    @Environment(\.riyal) private var colors

    var body: some View {
        let all = seen.union(waiting)
        let done = all.subtracting(waiting).count
        let left = waiting.count
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: left == 0 ? Words.string("sift_all_done", all.count)
                 : done == 0 ? Words.string("sift_left", left)
                 : Words.string("sift_done_left", done, left))
                .riyalFont(.subheadline, weight: 500)
                .foregroundStyle(colors.onSurface)
                .contentTransition(.numericText())
                .animation(.easeOut(duration: 0.3), value: left)
            // From the first answer: before it the bar was an empty grey line.
            if done > 0 {
                ProgressView(value: Double(done), total: Double(max(all.count, 1)))
                    .tint(left == 0 ? colors.success : colors.primary)
                    .animation(.easeOut(duration: 0.4), value: done)
            }
        }
        .padding(.vertical, 4)
    }
}
