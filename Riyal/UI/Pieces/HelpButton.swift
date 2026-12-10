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
                Image(systemName: "questionmark.circle")
            }
        }
        .alert(Text(verbatim: Words.string(title)), isPresented: $open) {
            Button(role: .cancel) {} label: { Text("action_got_it") }
        } message: {
            Text(verbatim: Words.string(text))
        }
    }
}

/// How far through a pile this visit has got (Review's messages, the records waiting for a
/// category), as a bar that fills as the cards go, and under it what is done and what is
/// left; green once nothing is (Android's `SiftBar`). Not shown when there was nothing to do.
struct SiftBar: View {
    /// What is still to answer, by id.
    let waiting: Set<String>

    @Environment(\.riyal) private var colors
    /// Everything seen waiting on this visit.
    @State private var seen: Set<String> = []

    var body: some View {
        let all = seen.union(waiting)
        let done = all.subtracting(waiting).count
        let left = waiting.count
        VStack(alignment: .leading, spacing: 6) {
            if !all.isEmpty {
                ProgressView(value: Double(done), total: Double(all.count))
                    .tint(left == 0 ? colors.success : colors.primary)
                    .animation(.easeOut(duration: 0.4), value: done)
                Text(verbatim: left == 0 ? Words.string("sift_all_done", all.count)
                     : done == 0 ? Words.string("sift_left", left)
                     : Words.string("sift_done_left", done, left))
                    .riyalFont(.caption1, weight: 500)
                    .foregroundStyle(colors.onSurfaceVariant)
            }
        }
        .padding(.horizontal, all.isEmpty ? 0 : 16)
        .padding(.vertical, all.isEmpty ? 0 : 8)
        .onAppear { seen.formUnion(waiting) }
        .onChange(of: waiting) { _, now in seen.formUnion(now) }
    }
}
