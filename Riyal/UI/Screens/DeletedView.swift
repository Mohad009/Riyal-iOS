import RiyalEngine
import SwiftUI

/// Settings › Deleted (Android's `DeletedScreen`): what was removed, a tap from coming back.
/// An account deleted (by itself, or with a sender said not to be a bank, which comes back
/// with it), a record removed, and every sender ignored.
struct DeletedView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors

    var body: some View {
        let records = model.bin
        let accounts = model.binAccounts
        let senders = model.ignoredSenders.sorted { $0.lowercased() < $1.lowercased() }
        List {
            if !accounts.isEmpty {
                Section {
                    ForEach(accounts, id: \.account.id) { entry in
                        row(restore: { model.restoreAccount(entry) }) {
                            Image(systemName: "building.columns")
                                .foregroundStyle(colors.onSurfaceVariant)
                                .frame(width: 40)
                        } text: {
                            Text(verbatim: entry.account.displayName).riyalFont(.body).lineLimit(1)
                            Text(verbatim: Words.string("deleted_when", Words.relativeTime(entry.atMillis)))
                                .riyalFont(.footnote)
                                .foregroundStyle(colors.onSurfaceVariant)
                        }
                    }
                } header: {
                    Text("deleted_accounts")
                }
            }
            if !records.isEmpty {
                Section {
                    ForEach(records, id: \.shown.id) { entry in
                        let t = entry.shown
                        row(restore: { model.restoreRecord(entry) }) {
                            CategoryBadge(categoryId: t.categoryId, size: 40)
                        } text: {
                            Text(verbatim: t.merchant.map(Bits.unmasked) ?? Categories.byId(t.categoryId).name)
                                .riyalFont(.body)
                                .lineLimit(1)
                            HStack(spacing: 0) {
                                MoneyText(minor: t.amountMinor, currency: t.currency, sign: .NONE, role: .second)
                                Text(verbatim: " · " + Words.string("deleted_when", Words.relativeTime(entry.atMillis)))
                                    .riyalFont(.subheadline)
                                    .lineLimit(1)
                            }
                            .foregroundStyle(colors.onSurfaceVariant)
                        }
                    }
                } header: {
                    Text("deleted_records")
                }
            }
            // In the list, as every other empty page: over an empty one the page was white.
            if records.isEmpty && accounts.isEmpty && senders.isEmpty {
                ContentUnavailableView {
                    Label { Text("deleted_empty_title") } icon: { Image(systemName: "trash") }
                } description: {
                    Text("deleted_empty_body")
                }
                .listRowBackground(Color.clear)
            }
            if !senders.isEmpty {
                Section {
                    ForEach(senders, id: \.self) { sender in
                        row(restore: { model.restoreSender(sender) }) {
                            Image(systemName: "nosign")
                                .foregroundStyle(colors.onSurfaceVariant)
                                .frame(width: 40)
                        } text: {
                            Text(verbatim: sender).riyalFont(.body).lineLimit(1)
                        }
                    }
                } header: {
                    Text("deleted_senders")
                }
            }
        }
        .navigationTitle(Text("deleted_title"))
    }

    private func row<Leading: View, Body: View>(restore: @escaping () -> Void, @ViewBuilder leading: () -> Leading,
                                                @ViewBuilder text: () -> Body) -> some View {
        HStack(spacing: 12) {
            leading()
            VStack(alignment: .leading, spacing: 2) { text() }
            Spacer(minLength: 0)
            Button(action: restore) { Text("action_restore") }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("restore")
        }
    }
}
