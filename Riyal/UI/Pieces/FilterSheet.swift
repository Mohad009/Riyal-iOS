import RiyalEngine
import SwiftUI

/// The filter's toolbar button. Filled while something is chosen, as Mail's is; the
/// count is spoken (Android's `FilterButton`, whose badge iOS's toolbar has no form of).
struct FilterButton: View {
    @Environment(AppModel.self) private var model
    @State private var open = false

    var body: some View {
        let count = model.filter.count
        Button { open = true } label: {
            Label {
                Text("txn_filters")
            } icon: {
                Image(systemName: count > 0 ? "line.3.horizontal.decrease.circle.fill"
                                            : "line.3.horizontal.decrease.circle")
            }
        }
        .accessibilityValue(count > 0 ? Text(verbatim: String(count)) : Text(verbatim: ""))
        .sheet(isPresented: $open) { FilterSheet() }
        .accessibilityIdentifier("filter")
    }
}

/// The app's one filter: accounts and categories, any number of each. A record shows when
/// it is in one of the chosen categories and touches one of the chosen accounts. It holds
/// on Home, Transactions and Analysis alike (Android's `FilterSheet`).
struct FilterSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.riyal) private var colors

    var body: some View {
        let filter = model.filter
        let used = Set(model.txns.map(\.categoryId))
        let categories = Categories.ALL.filter { used.contains($0.id) }
        NavigationStack {
            List {
                if !model.accounts.isEmpty {
                    Section {
                        ForEach(model.accounts, id: \.id) { account in
                            row(selected: filter.accounts.contains(account.id), id: "filter-account-" + account.id) {
                                model.toggleFilterAccount(account.id)
                            } label: {
                                Label {
                                    Text(verbatim: account.displayName)
                                } icon: {
                                    Image(systemName: account.shownKind.symbol).foregroundStyle(colors.primary)
                                }
                            }
                        }
                    } header: {
                        Text("label_account")
                    }
                }
                if !categories.isEmpty {
                    Section {
                        ForEach(categories, id: \.id) { category in
                            row(selected: filter.categories.contains(category.id), id: "filter-category-" + category.id) {
                                model.toggleFilterCategory(category.id)
                            } label: {
                                Label {
                                    Text(verbatim: category.name)
                                } icon: {
                                    CategoryIcon(categoryId: category.id)
                                }
                            }
                        }
                    } header: {
                        Text("label_category")
                    }
                }
            }
            .navigationTitle(Text("txn_filters"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // Always there, off while nothing is chosen, so nothing moves under the finger.
                    Button { model.clearFilter() } label: { Text("action_clear") }
                        .disabled(filter.count == 0)
                        .accessibilityIdentifier("filter-clear")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { dismiss() } label: { Text("sheet_done", tableName: "IOS") }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row<L: View>(selected: Bool, id: String, action: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: action) {
            HStack {
                label().riyalFont(.body).foregroundStyle(colors.onSurface)
                Spacer()
                if selected {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(colors.primary)
                }
            }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// What the filter holds, as chips to take off one at a time, so each screen says when it
/// shows less than everything, and what (Android's `ActiveFilters`).
struct ActiveFilters: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors

    var body: some View {
        let filter = model.filter
        if filter.count > 0 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.accounts.filter { filter.accounts.contains($0.id) }, id: \.id) { account in
                        chip(account.displayName) { model.toggleFilterAccount(account.id) }
                    }
                    ForEach(filter.categories.sorted(), id: \.self) { id in
                        chip(Categories.byId(id).name) { model.toggleFilterCategory(id) }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func chip(_ name: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) {
            HStack(spacing: 6) {
                Text(verbatim: name).lineLimit(1)
                Image(systemName: "xmark").font(.caption.weight(.semibold))
            }
            .riyalFont(.subheadline, weight: 500)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundStyle(colors.onSecondaryContainer)
            .background(colors.secondaryContainer, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityHint(Text("action_remove"))
        .accessibilityIdentifier("filter-chip")
    }
}
