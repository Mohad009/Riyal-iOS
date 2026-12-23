import RiyalEngine
import SwiftUI

/// What a period came to, as rows of a list's card: net, the screen's large figure, then
/// money out and in side by side under it (one under the other when the two don't fit
/// whole). Home and Analysis show the same card, so the figures are the same size on both;
/// Analysis adds how each compares with the period before (`previous`).
///
/// The colours stay on the small arrows and the comparisons; the figures are in the text
/// colour, net in red only when it is below zero.
struct PeriodSummary: View {
    let totals: Stats.MonthTotals
    let currency: String
    /// The equally long period before, for a comparison under each figure.
    var previous: Stats.MonthTotals?
    /// A line saying records in other currencies are left out (Analysis says it lower down).
    var notesOtherCurrencies = true

    @Environment(\.riyal) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("home_net")
                .riyalFont(.subheadline)
                .foregroundStyle(colors.onSurfaceVariant)
            MoneyText(minor: totals.net, currency: currency, sign: .NEGATIVE, role: .hero, roll: true)
                .foregroundStyle(totals.net < 0 ? colors.error : colors.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let previous {
                DeltaPill(now: totals.net, previous: previous.net, upIsGood: true)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)

        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                spent(whole: true)
                Divider()
                received(whole: true)
            }
            // The divider as tall as the two sides, and no taller.
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 12) {
                spent(whole: false)
                received(whole: false)
            }
        }
        .padding(.vertical, 4)

        if notesOtherCurrencies && totals.otherCurrencyCount > 0 {
            Text(verbatim: Words.string("home_other_currencies",
                                        Words.counted("count_transactions", totals.otherCurrencyCount)))
                .riyalFont(.footnote)
                .foregroundStyle(colors.onSurfaceVariant)
        }
    }

    private func spent(whole: Bool) -> some View {
        side("arrow.up.circle.fill", "label_expense", totals.spent, previous?.spent, upIsGood: false,
             tint: colors.error, whole: whole)
    }

    private func received(whole: Bool) -> some View {
        side("arrow.down.circle.fill", "label_income", totals.received, previous?.received, upIsGood: true,
             tint: colors.success, whole: whole)
    }

    /// One side of the net: its arrow in the colour of money out or in, its name, and its
    /// total, larger than the name. `whole`: at its full width, for `ViewThatFits` to see
    /// whether two fit side by side; stacked, a figure wider than the screen shrinks.
    @ViewBuilder
    private func side(_ symbol: String, _ label: LocalizedStringKey, _ minor: Int64, _ before: Int64?,
                      upIsGood: Bool, tint: Color, whole: Bool) -> some View {
        let content = VStack(alignment: .leading, spacing: 4) {
            Label {
                Text(label).foregroundStyle(colors.onSurfaceVariant)
            } icon: {
                Image(systemName: symbol).foregroundStyle(tint)
            }
            .labelStyle(.inline)
            .riyalFont(.subheadline)
            .lineLimit(1)
            if whole {
                MoneyText(minor: minor, currency: currency, sign: .NONE, style: MoneyRole.figure.style,
                          weight: MoneyRole.figure.weight, roll: true)
                    .foregroundStyle(colors.onSurface)
            } else {
                MoneyText(minor: minor, currency: currency, sign: .NONE, role: .figure, roll: true)
                    .foregroundStyle(colors.onSurface)
            }
            if let before {
                DeltaPill(now: minor, previous: before, upIsGood: upIsGood)
            }
        }
        if whole {
            content
                .fixedSize(horizontal: true, vertical: false)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        } else {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
        }
    }
}
