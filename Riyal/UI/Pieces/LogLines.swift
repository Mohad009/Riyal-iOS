import Observation
import RiyalEngine
import SwiftUI

/// The activity log's lines as they are written, while something shows them. The log
/// takes one observer at a time, which is all the screens need: the scan sheet, or the
/// activity log page.
@MainActor
@Observable
final class LogFeed {
    private(set) var lines: [LogLine] = Verbose.shared.lines

    func start() {
        lines = Verbose.shared.lines
        Verbose.shared.observe { [weak self] now in
            Task { @MainActor in self?.lines = now }
        }
    }

    func stop() { Verbose.shared.observe(nil) }
}

/// The log, one line per row in a monospaced face, each kind in its colour (Android's
/// `LogRow`), following the newest line as lines come.
struct LogLines: View {
    let lines: [LogLine]

    @Environment(\.riyal) private var colors

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        row(line).id(i)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onAppear { reader.scrollTo(lines.count - 1, anchor: .bottom) }
            .onChange(of: lines.count) { _, n in reader.scrollTo(n - 1, anchor: .bottom) }
        }
    }

    private func row(_ line: LogLine) -> some View {
        // The time is isolated, so Arabic text after it doesn't pull it to the other side.
        Text(verbatim: "\u{2066}[\(line.time)]\u{2069} " + line.text)
            .font(.system(size: 11, design: .monospaced))
            .lineSpacing(2)
            .foregroundStyle(color(line.kind))
            .textSelection(.enabled)
    }

    private func color(_ kind: LogLine.Kind) -> Color {
        switch kind {
        case .OK: colors.primary
        case .FAIL: colors.error
        case .SKIP: colors.onSurfaceVariant
        case .SCAN: colors.tertiaryText
        case .INFO: colors.onSurface
        }
    }
}
