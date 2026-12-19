import RiyalEngine
import SwiftUI
import UIKit

/// A scan the user asked for, as it runs and once it is done: what it is doing, a bar, then
/// what it found, over the log it writes (Android's `ScanSheetHost`). Closing it while it
/// runs only hides it; the scan carries on.
struct ScanSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var feed = LogFeed()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let note = model.scanSheetNote {
                Label {
                    Text(verbatim: note).riyalFont(.subheadline, weight: 500)
                        .accessibilityIdentifier("scan-note")
                } icon: {
                    Image(systemName: "tray.and.arrow.down").foregroundStyle(colors.primary)
                        .accessibilityHidden(true)
                }
            }
            head
            HStack {
                Text("scan_log_title").riyalFont(.subheadline, weight: 500)
                Spacer()
                Button {
                    UIPasteboard.general.string = Verbose.shared.dump()
                } label: { Text("action_copy") }
            }
            .padding(.top, 4)
            LogLines(lines: feed.lines)
                .background(colors.surfaceContainerHigh, in: .rect(cornerRadius: 16))
            Button { model.closeScanSheet() } label: {
                Text(model.isScanning ? "scan_hide" : "action_close")
                    .riyalFont(.headline, weight: 500)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear { feed.start() }
        .onDisappear { feed.stop() }
    }

    @ViewBuilder
    private var head: some View {
        switch model.scanState {
        case .running(let processed, let total, let phase, let noun):
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    ProgressView().controlSize(.large).frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: Words.string("scan_phase_ellipsis", Words.string(phase)))
                            .riyalFont(.title2, weight: 500)
                        Text(verbatim: total > 0
                             ? Words.string("scan_progress", processed, total, Words.string(noun))
                             : Words.string("scan_querying_ios"))
                            .riyalFont(.subheadline)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                }
                if total > 0 {
                    ProgressView(value: Double(processed), total: Double(total))
                }
            }
        case .done(let summary):
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(colors.primary)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("scan_done").riyalFont(.title2, weight: 500)
                        Text(verbatim: Words.string("scan_took",
                                                    String(format: "%.1f", Double(summary.tookMs) / 1000),
                                                    Words.counted("count_messages", summary.scanned)))
                            .riyalFont(.subheadline)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                }
                pills(summary)
            }
        case .failed(let key, let detail):
            HStack(spacing: 16) {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(colors.error)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("scan_failed").riyalFont(.title2, weight: 500)
                    Text(verbatim: detail ?? Words.string(key))
                        .riyalFont(.subheadline)
                        .foregroundStyle(colors.error)
                }
            }
        case .idle:
            EmptyView()
        }
    }

    /// What the scan found, as pills: on one line where they fit, else one under another.
    private func pills(_ s: ScanSummary) -> some View {
        let items = summaryPills(s)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { ForEach(items.indices, id: \.self) { items[$0] } }
            VStack(alignment: .leading, spacing: 8) { ForEach(items.indices, id: \.self) { items[$0] } }
        }
    }

    private func summaryPills(_ s: ScanSummary) -> [SummaryPill] {
        var out = [SummaryPill(text: Words.string("scan_pill_recorded", s.parsed),
                               fill: colors.primaryContainer, ink: colors.onPrimaryContainer)]
        if s.transfers > 0 {
            out.append(SummaryPill(text: Words.string("scan_pill_transfers", Words.counted("home_possible_transfers", s.transfers)),
                                   fill: colors.tertiaryContainer, ink: colors.onTertiaryContainer))
        }
        out.append(SummaryPill(text: Words.string("scan_pill_need_you", s.review),
                               fill: s.review > 0 ? colors.errorContainer : colors.surfaceContainerHigh,
                               ink: s.review > 0 ? colors.onErrorContainer : colors.onSurfaceVariant))
        out.append(SummaryPill(text: Words.string("scan_pill_skipped", s.skipped),
                               fill: colors.surfaceContainerHigh, ink: colors.onSurfaceVariant))
        return out
    }
}

/// One figure of a scan's summary on a tinted capsule (Android's `SummaryPill`).
struct SummaryPill: View {
    let text: String
    let fill: Color
    let ink: Color

    var body: some View {
        Text(verbatim: text)
            .riyalFont(.caption1, weight: 500)
            .foregroundStyle(ink)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(fill, in: .capsule)
    }
}

extension View {
    /// The scan sheet, wherever a scan can be asked for with it (`startScan(showSheet:)`).
    func scanSheet(_ model: AppModel) -> some View {
        sheet(isPresented: Binding(get: { model.scanSheetVisible },
                                   set: { if !$0 { model.closeScanSheet() } })) {
            ScanSheet()
        }
    }
}
