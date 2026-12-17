import RiyalEngine
import SwiftUI

/// A figure against the period before, as Analysis and a category's page say it.
enum Delta {
    /// "▲ 18%", "▼ 5%", "level", or "no baseline" when there was nothing before: a change
    /// from nothing is not a fact. `good` is nil when there is no direction to judge.
    static func of(_ now: Int64, _ previous: Int64, upIsGood: Bool) -> (text: String, good: Bool?) {
        guard let pct = Stats.deltaPct(now, previous) else { return (Words.string("an_no_baseline"), nil) }
        if abs(pct) < 0.005 { return (Words.string("an_level"), nil) }
        let n = Int((abs(pct) * 100).rounded())
        return (Words.string(pct > 0 ? "an_delta_up" : "an_delta_down", n), (pct > 0) == upIsGood)
    }
}

/// "▲ 18%" on a small pill coloured by whether that direction is welcome: spending more is
/// red, earning more is green, a plain pill when flat or with nothing to compare.
struct DeltaPill: View {
    let now: Int64
    let previous: Int64
    let upIsGood: Bool

    @Environment(\.riyal) private var colors

    var body: some View {
        let d = Delta.of(now, previous, upIsGood: upIsGood)
        let (fill, ink): (Color, Color) = switch d.good {
        case nil: (colors.surfaceContainerHighest, colors.onSurfaceVariant)
        case true?: (colors.successContainer, colors.onSuccessContainer)
        case false?: (colors.errorContainer, colors.onErrorContainer)
        }
        Text(verbatim: d.text)
            .riyalFont(.footnote, weight: 500)
            .lineLimit(1)
            .foregroundStyle(ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(fill, in: .capsule)
    }
}

/// The same, as coloured text under a legend row.
struct DeltaText: View {
    let now: Int64
    let previous: Int64
    var upIsGood = false

    @Environment(\.riyal) private var colors

    var body: some View {
        let d = Delta.of(now, previous, upIsGood: upIsGood)
        Text(verbatim: d.text)
            .riyalFont(.footnote)
            .foregroundStyle(d.good == nil ? colors.onSurfaceVariant : d.good! ? colors.success : colors.error)
    }
}

/// "up 18% on OMR 40.000 before", or nothing at all when both periods are empty
/// (Android's `ComparisonLine`).
struct ComparisonLine: View {
    let now: Int64
    let before: Int64
    let currency: String

    @Environment(\.riyal) private var colors

    var body: some View {
        if before > 0 || now > 0 {
            let pct = Stats.deltaPct(now, before)
            let text: String = if let pct {
                abs(pct) < 0.005 ? Words.string("compare_level")
                    : Words.string(pct > 0 ? "compare_up" : "compare_down", Int((abs(pct) * 100).rounded()),
                                   Money.format(before, currency))
            } else {
                Words.string("compare_nothing_before")
            }
            MoneyAwareText(text: text, style: .footnote)
                .foregroundStyle(colors.onSurfaceVariant)
        }
    }
}
