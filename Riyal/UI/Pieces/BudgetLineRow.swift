import RiyalEngine
import SwiftUI

/// One category's cap and what went on it, as a bar: Android's `BudgetLine`, shared by
/// Analysis's pacing card and, later, the budget card and its page. Over the cap, the
/// figures and the bar turn to the error colour.
struct BudgetLineRow: View {
    let line: Stats.BudgetLineProgress
    let currency: String

    @Environment(\.riyal) private var colors
    /// The badge grows with the text beside it.
    @ScaledMetric(relativeTo: .body) private var badgeSize: CGFloat = 36

    var body: some View {
        let category = Categories.byId(line.categoryId)
        HStack(spacing: 12) {
            CategoryBadge(categoryId: category.id, size: badgeSize)
            VStack(alignment: .leading, spacing: 6) {
                // On one line when both fit whole, the amounts under the name when not:
                // never "43.100 /" broken from its cap.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) {
                        name(category)
                        Spacer(minLength: 8)
                        amounts.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        name(category)
                        amounts
                    }
                }
                ProgressView(value: Double(min(max(line.fraction, 0), 1)))
                    .tint(line.over ? colors.error : colors.category(category.id))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func name(_ category: RiyalEngine.Category) -> some View {
        Text(verbatim: category.name)
            .riyalFont(.body)
            .lineLimit(1)
    }

    /// Spent and the cap, red once over it.
    private var amounts: some View {
        MoneyAwareText(text: Words.string("budget_bar_amounts",
                                          Money.format(line.spentMinor, currency),
                                          Money.format(line.capMinor, currency)),
                       style: MoneyRole.second.style, weight: 500)
            .foregroundStyle(line.over ? colors.error : colors.onSurfaceVariant)
    }
}
