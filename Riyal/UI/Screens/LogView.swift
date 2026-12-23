import RiyalEngine
import SwiftUI
import UIKit

/// Settings › Verbose log: every step Riyal took, as it is written, with Copy and Clear.
/// Android's is a dialog with the two buttons; iOS shows the lines themselves on a page,
/// since there is room for them and nothing else reads them out.
struct LogView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var feed = LogFeed()
    @State private var clearing = false

    var body: some View {
        VStack(spacing: 0) {
            Text("set_help_verbose")
                .riyalFont(.footnote)
                .foregroundStyle(colors.onSurfaceVariant)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            Divider()
            LogLines(lines: feed.lines)
        }
        .navigationTitle(Text("set_verbose_log"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    UIPasteboard.general.string = model.logText()
                    Verbose.shared.info(key: "log_note_log_copied")
                    Verbose.shared.flush()
                    model.notices.show(Words.string("log_copied_notice"))
                } label: {
                    Label { Text("action_copy") } icon: { Image(systemName: "doc.on.doc") }
                }
                .barInk()
                Button(role: .destructive) { clearing = true } label: {
                    Label { Text("action_clear") } icon: { Image(systemName: "trash") }
                }
            }
        }
        .confirmationDialog(Text("action_clear"), isPresented: $clearing) {
            Button(role: .destructive) { model.clearLog() } label: { Text("action_clear") }
        }
        .onAppear { feed.start() }
        .onDisappear { feed.stop() }
    }
}
