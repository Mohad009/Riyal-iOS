import RiyalEngine
import SwiftUI

private let reviewDate = "dd MMM yyyy, h:mm a"

private func reviewTime(_ millis: Int64) -> String {
    Dates.pattern(reviewDate).string(from: Date(timeIntervalSince1970: Double(millis) / 1000))
}

/// Needs review (Android's `ReviewScreen`): messages that matched the keywords but could not
/// be read on their own, and pairs that look like one movement of the user's own money.
/// Nothing was recorded for any of them: the user decides what each was, or dismisses it.
/// Answers teach the app; dismissed messages stay below, one tap from coming back.
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    /// The message the manual form is finishing, and whether to remember the answer.
    @State private var resolving: Resolving?

    private struct Resolving: Identifiable {
        let item: ReviewItem
        let learnSimilar: Bool
        var id: String { item.id }
    }

    var body: some View {
        let pending = model.reviews.filter { $0.state == ReviewItem.STATE_PENDING }
        let dismissed = model.reviews.filter { $0.state == ReviewItem.STATE_DISMISSED }
        let transfers = model.pendingTransfers
        // Confirmed pairs never reach this page, so it says so rather than looking as if
        // the app found nothing.
        let autoConfirmed = model.autoConfirmedCount
        let autoNote = model.prefs.autoConfirmTransfers && autoConfirmed > 0
            ? Words.string("review_auto_note", Words.counted("count_matching_pairs", autoConfirmed)) : nil

        List {
            if pending.isEmpty && dismissed.isEmpty && transfers.isEmpty {
                ContentUnavailableView {
                    Label { Text("review_all_clear_title") } icon: { Image(systemName: "checkmark.circle") }
                } description: {
                    Text(verbatim: Words.string("review_all_clear_subtitle") + (autoNote.map { "\n\n" + $0 } ?? ""))
                }
                .listRowBackground(Color.clear)
            } else {
                if !transfers.isEmpty {
                    Section {
                        Text("review_transfers_intro")
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
                    } header: {
                        Text(verbatim: Words.string("review_transfers_header", transfers.count))
                            .riyalFont(.headline, weight: 500)
                            .textCase(nil)
                    }
                    ForEach(transfers, id: \.id) { proposal in
                        Section { TransferCard(proposal: proposal) }
                            .listRowBackground(colors.tertiaryContainer)
                    }
                }
                if let autoNote {
                    Section {
                        Text(verbatim: autoNote)
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                    .listRowBackground(Color.clear)
                }
                Section {
                    Text(pending.isEmpty && transfers.isEmpty ? "review_intro_clear"
                         : pending.isEmpty ? "review_intro_only_transfers" : "review_intro")
                        .riyalFont(.subheadline)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                .listRowBackground(Color.clear)
                ForEach(pending, id: \.id) { item in
                    Section {
                        ReviewCard(item: item) { learn in resolving = Resolving(item: item, learnSimilar: learn) }
                    }
                }
                if !dismissed.isEmpty {
                    Section {
                        DisclosureGroup {
                            Text("review_dismissed_hint")
                                .riyalFont(.footnote)
                                .foregroundStyle(colors.onSurfaceVariant)
                            ForEach(dismissed, id: \.id) { item in dismissedRow(item) }
                        } label: {
                            Text(verbatim: Words.string("review_dismissed_header", dismissed.count))
                        }
                    }
                }
            }
        }
        // Above the list, so what is left stays in sight while the cards go.
        .safeAreaInset(edge: .top, spacing: 0) {
            SiftBar(waiting: Set(pending.map(\.id) + transfers.map { "t-" + $0.id }))
                .background(.bar)
        }
        .navigationTitle(Text("review_title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) { HelpButton(title: "review_title", text: "help_review") }
        }
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
        .sheet(item: $resolving) { open in
            let item = open.item
            ManualAddView(title: "review_what_was_this", atMillis: item.atMillis,
                          initialAmountMinor: item.amountMinor, initialCurrency: item.currency) { entry in
                model.resolveReview(item, amountMinor: entry.amountMinor, currency: entry.currency, type: entry.type,
                                    merchant: entry.merchant, categoryId: entry.categoryId,
                                    from: entry.from, to: entry.to, learnSimilar: open.learnSimilar)
            }
        }
    }

    /// A dismissed message: a plain row, one tap from coming back.
    private func dismissedRow(_ item: ReviewItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: item.sender).riyalFont(.subheadline, weight: 500).lineLimit(1)
                Text(verbatim: reviewTime(item.atMillis) + "\n" + item.body)
                    .riyalFont(.footnote)
                    .foregroundStyle(colors.onSurfaceVariant)
                    .lineLimit(3)
            }
            Spacer(minLength: 8)
            Button { model.restoreReview(item) } label: { Text("action_restore") }
                .buttonStyle(.borderless)
        }
    }
}

/// One nominated transfer, shown as the two messages it came from, so the user sees exactly
/// what would be merged. Deliberately two buttons and no default: accepting wrongly erases a
/// real expense and a real income from every total, so the app never does it on its own.
private struct TransferCard: View {
    let proposal: TransferProposal

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.left.arrow.right").foregroundStyle(colors.primary)
                VStack(alignment: .leading, spacing: 2) {
                    MoneyText(minor: proposal.amountMinor, currency: proposal.currency, sign: .NONE,
                              style: .headline, weight: 500)
                    Text(verbatim: reviewTime(proposal.atMillis)).riyalFont(.caption1)
                }
            }
            leg(.EXPENSE, Words.string("review_left_account",
                                       "− " + Money.format(proposal.amountMinor, proposal.currency), name(proposal.fromAccountId)))
            leg(.INCOME, Words.string("review_arrived_account",
                                      "+ " + Money.format(proposal.amountMinor, proposal.currency), name(proposal.toAccountId)))
            HStack(spacing: 8) {
                Spacer()
                Button { model.rejectTransfer(proposal) } label: { Text("review_keep_both") }
                    .buttonStyle(.bordered)
                Button { model.acceptTransfer(proposal) } label: { Text("review_yes_transfer") }
                    .buttonStyle(.borderedProminent)
            }
            .buttonBorderShape(.capsule)
        }
        .foregroundStyle(colors.onTertiaryContainer)
        .padding(.vertical, 6)
    }

    private func name(_ id: String?) -> String {
        model.accounts.first { $0.id == id }?.displayName ?? Words.string("review_unassigned_account")
    }

    /// One side: its arrow in Home's tone, and what happened.
    private func leg(_ type: TxnType, _ text: String) -> some View {
        let tone = colors.tone(type)
        return HStack(spacing: 10) {
            Image(systemName: type.symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tone.ink)
                .frame(width: 28, height: 28)
                .background(tone.fill, in: .circle)
            MoneyAwareText(text: text, style: .subheadline)
        }
    }
}

/// One message the app could not read on its own: who sent it and when, why it stopped, the
/// bank's own words, and the answers. A message that only lacked its direction is answered
/// in a tap or two, and the answer is about every message written like it. Anything else is
/// added by hand or dismissed. Picked first, saved second, so a stray tap never sends the
/// card away.
private struct ReviewCard: View {
    let item: ReviewItem
    let onResolve: (Bool) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @State private var expanded = false
    @State private var pick: ReadingPick?
    @State private var rememberChoice: Bool?
    @State private var kind: MessageKind?
    @State private var account: String?
    @State private var newAccount = false
    @State private var reading = false

    /// What a message that only lacked its direction can be, in the order offered: money
    /// out and in side by side, "not a transaction" on the row under them.
    private static let KINDS: [MessageKind] = [.OUT, .IN, .NONE]

    var body: some View {
        let choices = ReadingChoices(item.body, defaultCurrency: model.prefs.defaultCurrency)
        // A message the reader settled no amount in (every figure looked like a balance)
        // is still answered here when it quotes any: the user picks which moved.
        let answerable = item.directionOnly || !choices.amounts.isEmpty
        let start = choices.start(item.amountMinor, item.currency, nil)
        let current = pick ?? start
        let remember = rememberChoice ?? model.prefs.smartRules
        let live = model.accounts.filter { !$0.archived }
        // Where the money moved, asked only of a sender that holds none of the user's
        // accounts: left to the scan, it would become a bank of its own.
        let asksAccount = answerable && (kind == .IN || kind == .OUT) && !live.isEmpty
            && !AccountDiscovery.isKnownSender(model.accounts, item.sender)
        let canSave = kind != nil && (!asksAccount || account != nil || newAccount)
            && (item.directionOnly || current.amount != nil)

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "envelope.open")
                    .foregroundStyle(colors.onSecondaryContainer)
                    .frame(width: 40, height: 40)
                    .background(colors.secondaryContainer, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: item.sender).riyalFont(.subheadline, weight: 500).lineLimit(1)
                    Text(verbatim: reviewTime(item.atMillis))
                        .riyalFont(.caption1)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                Spacer(minLength: 8)
                if item.directionOnly, let amount = item.amountMinor {
                    MoneyText(minor: amount, currency: item.currency ?? "", sign: .NONE, style: .headline, weight: 500)
                }
            }
            // Why it stopped.
            Text(verbatim: ReviewReason.reasonText(item.reason))
                .riyalFont(.caption1, weight: 500)
                .foregroundStyle(item.directionOnly ? colors.onSecondaryContainer : colors.onErrorContainer)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(item.directionOnly ? colors.secondaryContainer : colors.errorContainer, in: .capsule)
            // The bank's words: three lines, and the rest on a tap.
            Text(verbatim: item.body)
                .riyalFont(.footnote)
                .foregroundStyle(colors.onSurfaceVariant)
                .lineLimit(expanded ? nil : 3)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(colors.surfaceContainerLowest, in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(colors.outlineVariant))
                .contentShape(.rect)
                .onTapGesture { expanded.toggle() }

            if !answerable {
                Toggle(isOn: Binding(get: { remember }, set: { rememberChoice = $0 })) {
                    Text("review_remember_similar").riyalFont(.subheadline)
                }
            }
            if answerable && !item.directionOnly {
                pickerStack(choices, current)
            } else if answerable && choices.worthAsking {
                // Read well enough to ask only the direction; what it read is a tap away.
                DisclosureGroup(isExpanded: $reading) {
                    pickerStack(choices, current)
                } label: {
                    Text("reading_title").riyalFont(.subheadline)
                }
            }
            if answerable {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(Self.KINDS, id: \.self) { option in
                        let tone = colors.tone(option)
                        Chip(selected: kind == option, fill: tone.fill, ink: tone.ink) { kind = option } label: {
                            Label { Text(LocalizedStringKey(option.labelKey)) } icon: { Image(systemName: option.symbol) }
                        }
                    }
                }
            }
            if asksAccount {
                VStack(alignment: .leading, spacing: 6) {
                    Text(kind == .OUT ? "review_account_from" : "review_account_into")
                        .riyalFont(.subheadline, weight: 500)
                    Text(verbatim: Words.string("review_account_why", item.sender))
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(live, id: \.id) { a in
                                Chip(selected: account == a.id) {
                                    account = a.id
                                    newAccount = false
                                } label: {
                                    Label { Text(verbatim: a.displayName) } icon: { Image(systemName: a.kind.symbol) }
                                }
                                .fixedSize()
                            }
                            Chip(selected: newAccount) {
                                newAccount = true
                                account = nil
                            } label: {
                                Label { Text("review_account_new") } icon: { Image(systemName: "plus") }
                            }
                            .fixedSize()
                        }
                    }
                    .scrollIndicators(.hidden)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button { model.dismissReview(item, alsoSimilar: remember) } label: { Text("action_dismiss") }
                    .buttonStyle(.bordered)
                if answerable {
                    Button {
                        guard let kind else { return }
                        model.teach(item, kind, accountId: asksAccount && !newAccount ? account : nil,
                                    fields: choices.fields(start, current, amountNeeded: !item.directionOnly))
                    } label: {
                        Text("action_save")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!canSave)
                } else {
                    Button { onResolve(remember) } label: {
                        Label { Text("review_add_manually") } icon: { Image(systemName: "plus") }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .buttonBorderShape(.capsule)
        }
        .padding(.vertical, 6)
    }

    /// The reading chips, in the card: outside a form, each section is its header over
    /// its chips.
    private func pickerStack(_ choices: ReadingChoices, _ current: ReadingPick) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ReadingPicker(choices: choices, pick: Binding(get: { current }, set: { pick = $0 }))
        }
        .riyalFont(.subheadline)
    }
}
