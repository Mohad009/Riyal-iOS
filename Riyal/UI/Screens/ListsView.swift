import RiyalEngine
import SwiftUI
import TipKit

/// Settings › Lists (Android's `ListsScreen`): what Riyal reads by and what it leaves out,
/// a tab each, and every entry one that can be taken back.
///
///  - Keywords: names filed under a category without asking, names always asked about,
///    and the kinds of message the user taught.
///  - Senders: everyone who has texted, and whether each is read.
///  - Ignored: the senders never read, and the kinds of message dismissed for good.
struct ListsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors

    enum Tab: CaseIterable {
        case keywords, senders, ignored

        var label: LocalizedStringKey {
            switch self {
            case .keywords: "lists_tab_keywords"
            case .senders: "lists_tab_senders"
            case .ignored: "lists_tab_ignored"
            }
        }

        var prompt: LocalizedStringKey {
            switch self {
            case .keywords: "lists_search_keywords"
            case .senders: "lists_search"
            case .ignored: "lists_search_ignored"
            }
        }
    }

    @State private var tab = Tab.keywords
    @State private var query = ""
    @State private var adding = false
    @State private var confirming: String?
    private let tip = ListsSwipeTip()

    var body: some View {
        let q = Stats.searchKey(query)
        List {
            if tab != .senders {
                TipView(tip).listRowBackground(Color.clear)
            }
            switch tab {
            case .keywords: keywords(q)
            case .senders: senders(q)
            case .ignored: ignored(q)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker(selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { t in Text(t.label).tag(t) }
            } label: {
                Text("set_lists")
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)
            .accessibilityIdentifier("lists-tabs")
        }
        // Each list has its own search, so moving to another list empties it.
        .searchable(text: $query, prompt: Text(tab.prompt))
        .onChange(of: tab) { _, _ in query = "" }
        .navigationTitle(Text("set_lists"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $adding) { KeywordRuleSheet() }
        .alert(Text(verbatim: Words.string("setup_not_my_bank_title", confirming ?? "")),
               isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } })) {
            Button(role: .destructive) {
                if let sender = confirming { model.ignoreSender(sender) }
                confirming = nil
            } label: { Text("lists_choice_ignore") }
            Button(role: .cancel) { confirming = nil } label: { Text("action_cancel") }
        } message: {
            Text("setup_not_my_bank_body")
        }
    }

    // MARK: - Keywords

    @ViewBuilder
    private func keywords(_ q: String) -> some View {
        let searching = !q.isEmpty
        let samples = Dictionary(model.templates.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        // A keyword by its words or its category; a taught kind by its message or its sender.
        let rules = model.rules.sorted { $0.pattern < $1.pattern }.filter {
            matches($0.pattern, q) || matches(Categories.byId($0.categoryId).name, q)
        }
        let asked = model.askEachTime.sorted().filter { matches($0, q) }
        let taught = model.labels.sorted { $0.value.atMillis > $1.value.atMillis }.filter { key, _ in
            let sample = samples[key]
            return [key, sample?.sampleBody, sample?.sender].compactMap { $0 }.contains { matches($0, q) }
        }

        // A search shows only what it found, under the titles of the lists it was found in.
        if searching && rules.isEmpty && asked.isEmpty && taught.isEmpty {
            noMatch
        }
        if !searching || !rules.isEmpty || !asked.isEmpty {
            Section {
                if !searching {
                    Button { adding = true } label: {
                        Label { Text("cats_add_keyword") } icon: { Image(systemName: "plus") }
                    }
                    .accessibilityIdentifier("keyword-add")
                }
                ForEach(rules, id: \.self) { rule in
                    entry(rule.pattern, Words.string("cats_filed_as", Categories.byId(rule.categoryId).name)) {
                        CategoryBadge(categoryId: rule.categoryId, size: 32)
                    }
                    .swipeLeft { forget { model.removeRule(rule.pattern) } }
                }
                if !asked.isEmpty {
                    Text("cats_asked_every_time")
                        .riyalFont(.subheadline, weight: 500)
                        .padding(.top, 6)
                    ForEach(asked, id: \.self) { name in
                        entry(name, Words.string("cats_never_rule")) { badge("questionmark", colors.secondaryContainer, colors.onSecondaryContainer) }
                            .swipeLeft {
                                Button(role: .destructive) {
                                    ListsSwipeTip().invalidate(reason: .actionPerformed)
                                    model.setAskEachTime(name, false)
                                } label: { Label { Text("action_remove") } icon: { Image(systemName: "trash") } }
                            }
                    }
                }
            } header: {
                Text("cats_learned_title")
            } footer: {
                if !searching {
                    Text(LocalizedStringKey(model.rules.isEmpty && model.askEachTime.isEmpty ? "cats_learned_empty" : "cats_learned_intro"))
                }
            }
        }
        if !searching || !taught.isEmpty {
            Section {
                ForEach(taught, id: \.key) { key, label in
                    taughtRow(key, label, samples[key])
                        .swipeLeft { forget { model.forgetTaught(key) } }
                }
            } header: {
                Text("lists_taught_title")
            } footer: {
                if !searching {
                    Text(LocalizedStringKey(taught.isEmpty ? "lists_taught_empty" : "lists_taught_intro"))
                }
            }
        }
    }

    private func taughtRow(_ key: String, _ label: TemplateLabel, _ sample: TemplateStat?) -> some View {
        let parts = key.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        // A message it was taught on reads better than the template itself; the template is
        // all there is when no message of the kind is in the inbox.
        let title = sample.map(\.sampleBody).flatMap { $0.kIsBlank ? nil : $0 } ?? (parts.count > 1 ? parts[1] : key)
        let account = label.accountId.flatMap { id in model.accounts.first { $0.id == id } }
        let detail = [
            sample?.sender ?? parts.first ?? "",
            Words.string(label.kind.labelKey),
            // The account it was taught to go to, for a sender that holds none.
            account.map { Words.string(label.kind == .OUT ? "lists_taught_from" : "lists_taught_into", $0.displayName) },
            sample.flatMap { $0.count > 0 ? Words.counted("count_messages", $0.count) : nil },
        ].compactMap { $0 }.joined(separator: " · ")
        let tone = colors.tone(label.kind)
        return entry(title, detail, lines: 3) { badge(label.kind.symbol, tone.fill, tone.ink) }
    }

    // MARK: - Senders

    /// Everyone who has texted, as the scans found them: read first, then left out, then
    /// ignored. A tap opens what the sender can be, with the one it is now ticked; ignoring
    /// one that holds accounts asks first, because they go too.
    @ViewBuilder
    private func senders(_ q: String) -> some View {
        let rows = SenderLists.rows(Array(model.senders), model.accounts, model.ignoredSenders, model.addedSenders)
        let shown = q.isEmpty ? rows : rows.filter { Stats.searchKey($0.sender).contains(q) }
        let evidence = Dictionary(model.moneySenders.map { ($0.sender.kTrim.lowercased(), $0) },
                                  uniquingKeysWith: { a, _ in a })
        if !q.isEmpty && shown.isEmpty {
            noMatch
        }
        Section {
            ForEach(shown, id: \.sender) { row in
                senderRow(row, evidence[row.sender.kTrim.lowercased()])
            }
        } footer: {
            if q.isEmpty {
                // iPhone has no inbox of its own for Riyal to read: only the messages it kept.
                if rows.isEmpty {
                    Text("lists_senders_empty_ios", tableName: "IOS")
                } else {
                    Text("lists_senders_intro")
                }
            }
        }
    }

    private enum SenderChoice: CaseIterable {
        case read, leaveOut, ignore

        var label: LocalizedStringKey {
            switch self {
            case .read: "lists_choice_read"
            case .leaveOut: "lists_choice_leave_out"
            case .ignore: "lists_choice_ignore"
            }
        }

        var symbol: String {
            switch self {
            case .read: "envelope.open"
            case .leaveOut: "message"
            case .ignore: "nosign"
            }
        }
    }

    private func senderRow(_ row: SenderLists.Row, _ money: SenderEvidence?) -> some View {
        let (symbol, status): (String, String) = switch row.status {
        case .BANK: ("building.columns", "lists_status_bank")
        case .ADDED: ("checkmark.circle", "lists_status_added")
        case .LEFT_OUT: ("message", "lists_status_left_out")
        case .PHONE: ("message", "lists_status_phone")
        case .ADVERT: ("message", "lists_status_advert")
        case .IGNORED: ("nosign", "lists_status_ignored")
        }
        let now: SenderChoice = switch row.status {
        case .BANK, .ADDED: .read
        case .LEFT_OUT, .PHONE, .ADVERT: .leaveOut
        case .IGNORED: .ignore
        }
        // A bank is read unless it is ignored; there is no leaving one out.
        let choices: [SenderChoice] = row.bank ? [.read, .ignore] : SenderChoice.allCases
        // Left out by its name, though its balance says it holds money: why to read it.
        let detail = money != nil && row.status == .LEFT_OUT
            ? Words.string(status) + " · " + Words.moneyEvidence(money!)
            : Words.string(status)
        return Menu {
            ForEach(choices, id: \.self) { choice in
                Button {
                    guard choice != now else { return }
                    choose(choice, row)
                } label: {
                    Label { Text(choice.label) } icon: {
                        Image(systemName: choice == now ? "checkmark" : choice.symbol)
                    }
                }
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .foregroundStyle(row.read ? colors.primary : colors.onSurfaceVariant)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: row.sender).riyalFont(.body).lineLimit(1)
                    Text(verbatim: detail).riyalFont(.footnote).foregroundStyle(colors.onSurfaceVariant)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(colors.onSurface)
            .contentShape(.rect)
        }
    }

    private func choose(_ choice: SenderChoice, _ row: SenderLists.Row) {
        switch choice {
        case .read:
            if row.status == .IGNORED && row.bank { model.restoreSender(row.sender) } else { model.readSender(row.sender) }
        case .leaveOut:
            model.leaveOutSender(row.sender)
        case .ignore:
            if model.holdsAccounts(row.sender) { confirming = row.sender } else { model.ignoreSender(row.sender) }
        }
    }

    // MARK: - Ignored

    /// The senders never read, and the kinds of message dismissed for good, each one a tap
    /// from coming back.
    @ViewBuilder
    private func ignored(_ q: String) -> some View {
        let searching = !q.isEmpty
        let senders = model.ignoredSenders.sorted { $0.lowercased() < $1.lowercased() }
            .filter { matches($0, q) }
        // A dismissed kind by its message or its sender.
        let kinds = model.muted.sorted { $0.at > $1.at }.filter { kind in
            [kind.sample, kind.template, kind.sender].contains { matches($0, q) }
        }
        if searching && senders.isEmpty && kinds.isEmpty {
            noMatch
        }
        if !searching || !senders.isEmpty {
            Section {
                ForEach(senders, id: \.self) { sender in
                    entry(sender, Words.string("lists_status_ignored")) {
                        badge("nosign", colors.secondaryContainer, colors.onSecondaryContainer)
                    }
                    .swipeLeft { restore { model.restoreSender(sender) } }
                }
                if !searching {
                    Button { tab = .senders } label: { Text("lists_find_sender") }
                }
            } header: {
                Text("lists_ignored_senders")
            } footer: {
                if !searching {
                    Text(LocalizedStringKey(senders.isEmpty ? "lists_ignored_senders_empty" : "lists_ignored_senders_intro"))
                }
            }
        }
        if !searching || !kinds.isEmpty {
            Section {
                ForEach(kinds, id: \.template) { kind in
                    let after = kind.template.split(separator: "|", maxSplits: 1).dropFirst().first.map(String.init)
                    entry(kind.sample.kIsBlank ? (after ?? kind.template) : kind.sample,
                          Words.string("lists_kind_detail", kind.sender, Words.relativeTime(kind.at)), lines: 3) {
                        badge("tray", colors.secondaryContainer, colors.onSecondaryContainer)
                    }
                    .swipeLeft { restore { model.undismissKind(kind) } }
                }
            } header: {
                Text("lists_dismissed_title")
            } footer: {
                if !searching {
                    Text(LocalizedStringKey(kinds.isEmpty ? "lists_dismissed_empty" : "lists_dismissed_intro"))
                }
            }
        }
    }

    // MARK: - Pieces

    private var noMatch: some View {
        ContentUnavailableView.search(text: query)
            .listRowBackground(Color.clear)
    }

    /// One entry: what it is and what it means, with the way to take it back behind a swipe.
    private func entry<Leading: View>(_ title: String, _ detail: String, lines: Int? = nil,
                                      @ViewBuilder leading: () -> Leading) -> some View {
        HStack(spacing: 12) {
            leading()
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).riyalFont(.subheadline).lineLimit(lines)
                Text(verbatim: detail).riyalFont(.caption1).foregroundStyle(colors.onSurfaceVariant)
            }
        }
        .padding(.vertical, 2)
    }

    /// A round icon in a tone, at an entry's start.
    private func badge(_ symbol: String, _ fill: Color, _ ink: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(ink)
            .frame(width: 32, height: 32)
            .background(fill, in: .circle)
    }

    /// Forgetting a learned entry takes something away, so it is drawn as removing is.
    private func forget(_ action: @escaping () -> Void) -> some View {
        Button(role: .destructive) {
            ListsSwipeTip().invalidate(reason: .actionPerformed)
            action()
        } label: { Label { Text("cats_forget") } icon: { Image(systemName: "trash") } }
    }

    /// Restoring an ignored entry brings something back, so it is drawn as archiving is.
    private func restore(_ action: @escaping () -> Void) -> some View {
        Button {
            ListsSwipeTip().invalidate(reason: .actionPerformed)
            action()
        } label: { Label { Text("action_restore") } icon: { Image(systemName: "arrow.uturn.backward") } }
        .tint(colors.primary)
    }
}

/// Whether `text` holds the search `q` (already a search key). An empty search holds
/// everything, as Kotlin's `in` does; Foundation's `contains("")` is false, which left
/// every list empty until something was typed.
private func matches(_ text: String, _ q: String) -> Bool {
    q.isEmpty || Stats.searchKey(text).contains(q)
}

private extension View {
    /// An entry's one action, uncovered by a swipe to the left of the screen in either
    /// language, so the tip's words hold in Arabic too (as Transactions' rows).
    func swipeLeft<Actions: View>(@ViewBuilder _ actions: () -> Actions) -> some View {
        modifier(SwipeLeft(actions: actions()))
    }
}

private struct SwipeLeft<Actions: View>: ViewModifier {
    let actions: Actions
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        content.swipeActions(edge: direction == .rightToLeft ? .leading : .trailing, allowsFullSwipe: false) {
            actions
        }
    }
}

/// Lists' stand-in for Android's swipe tour: every entry's Forget or Restore waits behind
/// a swipe, so the first visit says so.
struct ListsSwipeTip: Tip {
    var title: Text { Text("lists_tour_title") }
    var message: Text? { Text("lists_tour_text") }
    var image: Image? { Image(systemName: "hand.draw") }
}

/// A keyword taught by hand, rather than by correcting a record and leaving "Always" on
/// (Android's `KeywordRuleDialog`). It writes the same rule that switch does, so there is
/// one mechanism and one list.
///
/// The rule is for one side of the ledger: the same party can pay the user and be paid, and
/// a category chosen for one direction must not file the other.
struct KeywordRuleSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var type = TxnType.EXPENSE
    @State private var categoryId = Categories.DEFAULT_EXPENSE
    /// Frozen for this sheet, so the tiles don't move between two taps.
    @State private var use: [String: Int]?

    var body: some View {
        let pattern = UserRule.patternOf(text)
        // A name marked "ask me every time" would have its rule dropped as soon as it was
        // written, so say so here instead of taking the word and quietly dropping it.
        let blocked = !pattern.kIsBlank && model.askEachTime.contains(pattern)
        // As the categorizer matches: short ASCII words match whole only.
        let wholeWord = pattern.count <= 4 && pattern.allSatisfy { ("a"..."z").contains($0) }
        NavigationStack {
            Form {
                Section {
                    TextField(text: $text) { Text("cats_keyword_word") }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("keyword-word")
                }
                Section {
                    HStack(spacing: 8) {
                        ForEach([TxnType.EXPENSE, .INCOME], id: \.self) { option in
                            let tone = colors.tone(option)
                            Chip(selected: type == option, fill: tone.fill, ink: tone.ink) {
                                type = option
                                categoryId = Categories.defaultFor(option)
                            } label: {
                                Label { Text(option.labelKey) } icon: { Image(systemName: option.symbol) }
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    CategoryTiles(type: type, selected: categoryId, use: use ?? model.categoryUse) { categoryId = $0 }
                } footer: {
                    if blocked {
                        Text(verbatim: Words.string("cats_keyword_blocked", pattern)).foregroundStyle(colors.error)
                    } else if !pattern.kIsBlank {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: Words.string(type == .INCOME ? "cats_keyword_effect_in" : "cats_keyword_effect_out",
                                                        pattern, Categories.byId(categoryId).name))
                            if wholeWord {
                                Text(verbatim: Words.string("cats_keyword_whole", pattern))
                            }
                        }
                    }
                }
            }
            .navigationTitle(Text("cats_add_keyword"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        model.addRule(pattern, categoryId)
                        dismiss()
                    } label: { Text("action_save") }
                        .disabled(pattern.kIsBlank || blocked)
                }
            }
            .onAppear { if use == nil { use = model.categoryUse } }
        }
    }
}
