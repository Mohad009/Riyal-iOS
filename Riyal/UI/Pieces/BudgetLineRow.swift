import RiyalEngine
import SwiftUI

/// One category's cap and what went on it, as a bar: Android's `BudgetLine`, shared by
/// Analysis's pacing card and, later, the budget card and its page. Over the cap, the
/// figures and the bar turn to the error colour.
struct BudgetLineRow: View {
    let line: Stats.BudgetLineProgress
    let currency: String

    @Environment(\.riyal) private var colors

    var body: some View {
        let category = Categories.byId(line.categoryId)
        HStack(spacing: 12) {
            CategoryBadge(categoryId: category.id, size: 36)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verbatim: category.name)
                        .riyalFont(.subheadline)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    MoneyAwareText(text: Words.string("budget_bar_amounts",
                                                      Money.format(line.spentMinor, currency),
                                                      Money.format(line.capMinor, currency)),
                                   style: .caption1, weight: 500)
                        .foregroundStyle(line.over ? colors.error : colors.onSurfaceVariant)
                }
                ProgressView(value: Double(min(max(line.fraction, 0), 1)))
                    .tint(line.over ? colors.error : colors.category(category.id))
            }
        }
        .accessibilityElement(children: .combine)
    }
}
