import Charts
import RiyalEngine
import SwiftUI

/// Cash flow bars and the running total (Android's `ChartsCard`), one at a time: they
/// answer different questions about the same period ("when did it happen" and "how did it
/// add up"), and both at once buries whichever one was wanted. Drawn where they land: no
/// growing bars, no lines sweeping in.
struct AnalysisCharts: View {
    let flow: [Stats.CashflowPoint]
    let trend: [Stats.TrendPoint]
    let currency: String

    @Environment(\.riyal) private var colors
    @State private var showTrend = false
    /// Taller with larger text, so the axis labels keep room for the marks.
    @ScaledMetric(relativeTo: .caption) private var chartHeight: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker(selection: $showTrend) {
                Text("an_cashflow").tag(false)
                Text("an_running_total").tag(true)
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("charts-switch")
            Text(showTrend ? "an_running_total_note" : "an_cashflow_note")
                .riyalFont(.footnote)
                .foregroundStyle(colors.onSurfaceVariant)

            let enough = showTrend ? trend.count >= 2 : !flow.isEmpty
            if !enough {
                Text("an_not_enough")
                    .riyalFont(.subheadline)
                    .foregroundStyle(colors.onSurfaceVariant)
            } else if showTrend {
                Chart {
                    ForEach(Array(trend.enumerated()), id: \.offset) { i, p in
                        LineMark(x: .value("x", i), y: .value("out", Double(p.spentCumulative)), series: .value("s", "out"))
                            .foregroundStyle(colors.error)
                        LineMark(x: .value("x", i), y: .value("in", Double(p.receivedCumulative)), series: .value("s", "in"))
                            .foregroundStyle(colors.success)
                    }
                }
                .chartXAxis { labels(trend.map(\.label)) }
                .chartYAxis { amounts }
                .frame(height: chartHeight)
            } else {
                Chart {
                    ForEach(Array(flow.enumerated()), id: \.offset) { i, p in
                        BarMark(x: .value("x", i), y: .value("out", Double(p.spent)), width: .fixed(10))
                            .position(by: .value("s", "out"))
                            .foregroundStyle(colors.error)
                        BarMark(x: .value("x", i), y: .value("in", Double(p.received)), width: .fixed(10))
                            .position(by: .value("s", "in"))
                            .foregroundStyle(colors.success)
                    }
                }
                .chartXAxis { labels(flow.map(\.label)) }
                .chartYAxis { amounts }
                .frame(height: chartHeight)
            }

            HStack(spacing: 14) {
                legend(colors.error, "an_legend_out")
                legend(colors.success, "an_legend_in")
            }
        }
        .transaction { $0.animation = nil }
        .padding(.vertical, 6)
    }

    /// The x axis names each point by its own label (a day, a week, a month).
    private func labels(_ names: [String]) -> some AxisContent {
        AxisMarks(values: .automatic(desiredCount: 6)) { value in
            AxisValueLabel {
                if let i = value.as(Int.self), names.indices.contains(i) {
                    Text(verbatim: names[i]).riyalFont(.caption2)
                }
            }
        }
    }

    /// Amounts in whole units: minor units would make every tick unreadable.
    private var amounts: some AxisContent {
        AxisMarks { value in
            AxisGridLine()
            AxisValueLabel {
                if let minor = value.as(Double.self) {
                    Text(verbatim: wholeUnits(Int64(minor))).riyalFont(.caption2)
                }
            }
        }
    }

    private func wholeUnits(_ minor: Int64) -> String {
        var scale: Int64 = 1
        for _ in 0..<Money.decimalsFor(currency) { scale *= 10 }
        return String(minor / scale)
    }

    private func legend(_ color: Color, _ label: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).riyalFont(.caption1).foregroundStyle(colors.onSurfaceVariant)
        }
    }
}
