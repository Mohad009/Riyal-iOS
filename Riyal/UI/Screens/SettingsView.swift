import RiyalEngine
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings as the phone's own settings app lays them out (Android's `SettingsScreen`): a
/// short status at the top, then groups of rows, each an icon, a name and what it is set
/// to, with a switch where it holds a value.
///
/// iOS differs where the phone does: the language is set in the iPhone's Settings, the
/// scanning rows are about Riyal's own inbox (live capture and history brought in, no SMS
/// permission and no "how far back"), and there are no in-app updates.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    private enum Sheet: String, Identifiable {
        case currency, rates, backup, repair
        var id: String { rawValue }
    }

    /// A file made and waiting for the save sheet: an export or a backup, and what to say
    /// in the log once it is written.
    private struct Saving {
        enum Kind { case csv(count: Int), backup(Set<Backup.Part>, withMessages: Bool) }
        let file: TextFile
        let name: String
        let type: UTType
        let kind: Kind
    }

    @State private var sheet: Sheet?
    @State private var importer = HistoryImporter()
    @State private var wiping = false
    @State private var exporting = false
    /// The last file made for saving; kept after the save sheet closes, so its completion,
    /// which may come after, still knows what was saved.
    @State private var saving: Saving?
    @State private var savingShown = false
    /// The backup chosen in its sheet, made once the sheet has gone: the save sheet can't
    /// open while another is still closing.
    @State private var backupChosen: (parts: Set<Backup.Part>, withMessages: Bool)?
    @State private var lastCapture: Int64?

    var body: some View {
        List {
            Section { SettingsStatus() }

            Section {
                languageRow
                Button { sheet = .currency } label: {
                    row("dollarsign.circle", "set_default_currency") {
                        HStack(spacing: 6) {
                            CurrencySign(code: model.defaultCurrency, style: .footnote)
                            Text(verbatim: Currencies.of(model.defaultCurrency).map { Words.string($0.nameKey) }
                                 ?? model.defaultCurrency)
                        }
                    }
                }
                .accessibilityIdentifier("setting-currency")
                Button { sheet = .rates } label: {
                    row("arrow.left.arrow.right.circle", "cur_rates_title") { Text("cur_rates_short") }
                }
                .accessibilityIdentifier("setting-rates")
            } header: {
                Text("set_section_general")
            }

            scanning

            money

            Section {
                Button { exporting = true } label: {
                    row("square.and.arrow.up", "set_export_txns", chevron: false) { Text("set_export_detail") }
                }
                .accessibilityIdentifier("setting-export")
                Button { sheet = .backup } label: {
                    row("externaldrive", "set_backup", chevron: false) { Text("set_backup_detail") }
                }
                .accessibilityIdentifier("setting-backup")
                // Nothing changes on picking a file: what is in it is offered first.
                Button { importer.picking = .backup } label: {
                    row("arrow.counterclockwise", "set_restore", chevron: false) { Text("set_restore_detail") }
                }
                .accessibilityIdentifier("setting-restore")
                // iPhone's other ways in for old messages, beside the backup (Setup's
                // history step offers the same three).
                Button { importer.picking = .export } label: {
                    row("doc.text", "history_export_title", table: "IOS", chevron: false) {
                        Text("history_export_detail", tableName: "IOS")
                    }
                }
                .accessibilityIdentifier("setting-history-export")
                Button { importer.pasting = true } label: {
                    row("doc.on.clipboard", "history_paste_title", table: "IOS", chevron: false) {
                        Text("history_paste_detail", tableName: "IOS")
                    }
                }
                .accessibilityIdentifier("setting-paste")
                // Riyal's inbox read again the way this version reads it, from a clean start;
                // what that changes is asked first.
                Button {
                    model.checkRepair()
                    if model.repair != .idle { sheet = .repair }
                } label: {
                    row("wrench.and.screwdriver", "set_repair", chevron: false) { Text("set_repair_detail") }
                }
                .disabled(model.isScanning || model.repairReading)
                .accessibilityIdentifier("setting-repair")
                NavigationLink(value: Page.log) {
                    row("text.alignleft", "set_verbose_log", chevron: false) { Text("set_log_detail") }
                }
                .accessibilityIdentifier("setting-log")
            } header: {
                Text("set_card_data")
            } footer: {
                // The plan's backup reminder: there is no phone inbox to read again.
                Text("set_data_footer_ios", tableName: "IOS")
            }

            Section {
                Label {
                    Text(verbatim: Words.string("upd_app_version", AppModel.version)).riyalFont(.body)
                } icon: {
                    Image(systemName: "info.circle")
                }
                NavigationLink(value: Page.changelog) {
                    row("doc.text.magnifyingglass", "upd_changelog", chevron: false) { Text("upd_changelog_detail") }
                }
                .accessibilityIdentifier("setting-changelog")
                NavigationLink(value: Page.privacy) {
                    row("hand.raised", "privacy_title", table: "IOS", chevron: false) {
                        Text("privacy_detail", tableName: "IOS")
                    }
                }
                .accessibilityIdentifier("setting-privacy")
            } header: {
                Text("set_card_about")
            }

            // Kept away from everything else: the one control here that cannot be undone.
            Section {
                Button(role: .destructive) { wiping = true } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("set_wipe_title").riyalFont(.body)
                            Text("set_danger_body_ios", tableName: "IOS")
                                .riyalFont(.footnote)
                                .foregroundStyle(colors.onSurfaceVariant)
                        }
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
                .foregroundStyle(colors.error)
                .accessibilityIdentifier("setting-wipe")
            } header: {
                Text("set_danger_title")
            }
        }
        .navigationTitle(Text("tab_settings"))
        .refreshable {
            await model.scanFinished()
            model.startScan(showSheet: false)
            await model.scanFinished()
        }
        .task { await readLastCapture() }
        .task { await offerDemoBackup() }
        // iOS's answer about notifications can change in the iPhone's Settings meanwhile.
        .task(id: scenePhase) {
            if scenePhase == .active { await model.refreshNoticeStatus() }
        }
        .historyImport(importer) { line in
            // Read straight away: history added behind the scan's mark makes the next scan
            // read everything (`ScanWindow.noteAdded`). What came in is said at the top of the
            // scan sheet that reads it.
            model.scanSheetNote = line
            Task {
                await model.scanFinished()
                model.startScan()
            }
        }
        .sheet(item: $sheet, onDismiss: sheetClosed) { which in
            switch which {
            case .currency:
                CurrencyPickerSheet(selected: model.defaultCurrency) { model.setDefaultCurrency($0) }
            case .rates:
                ExchangeRatesSheet()
            case .backup:
                BackupSheet(parts: model.lastBackupParts, withMessages: model.backupIncludeMessages) { parts, withMessages in
                    backupChosen = (parts, withMessages)
                    sheet = nil
                }
            case .repair:
                RepairSheet()
            }
        }
        .alert(Text(verbatim: Words.string("set_export_title", Words.counted("count_records", model.txns.count))),
               isPresented: $exporting) {
            if !model.txns.isEmpty {
                Button {
                    Task {
                        let count = model.txns.count
                        let csv = await model.exportCsv()
                        saving = Saving(file: TextFile(csv), name: "riyal-transactions.csv",
                                        type: .commaSeparatedText, kind: .csv(count: count))
                        savingShown = true
                    }
                } label: { Text("action_export") }
            }
            Button(role: .cancel) {} label: { Text("action_cancel") }
        } message: {
            Text(LocalizedStringKey(model.txns.isEmpty ? "set_export_empty" : "set_export_body"))
        }
        // A cancelled save calls nothing (the cancellation callback is not offered for a
        // document), so Android's "backup cancelled" line has no iOS twin.
        .fileExporter(isPresented: $savingShown, document: saving?.file,
                      contentType: saving?.type ?? .json, defaultFilename: saving?.name) { result in
            guard let done = saving else { return }
            switch done.kind {
            case .csv(let count): model.noteExported(result, count: count)
            case .backup(let parts, let withMessages): model.noteBackup(result, parts: parts, withMessages: withMessages)
            }
        }
        .alert(Text("set_wipe_title"), isPresented: $wiping) {
            Button(role: .destructive) {
                Task { await model.wipeAll() }
            } label: { Text("action_delete") }
            Button(role: .cancel) {} label: { Text("action_cancel") }
        } message: {
            Text("set_wipe_body_ios", tableName: "IOS")
        }
        .fullScreenCover(isPresented: Binding(get: { model.setupDone && model.setup != nil },
                                              set: { if !$0 { model.closeSetup() } })) {
            if let setup = model.setup {
                SetupView(setup: setup) {
                    setup.cancel()
                    model.closeSetup()
                }
            }
        }
    }

    /// Whichever sheet closed: a repair not accepted is cancelled (nothing if it was
    /// applied or none ran), and a backup chosen is made.
    private func sheetClosed() {
        model.cancelRepair()
        makeChosenBackup()
    }

    private func makeChosenBackup() {
        guard let chosen = backupChosen else { return }
        backupChosen = nil
        Task {
            guard let json = await model.backupJson(chosen.parts, withMessages: chosen.withMessages) else { return }
            saving = Saving(file: TextFile(json), name: "riyal-backup-" + Self.today() + ".json",
                            type: .json, kind: .backup(chosen.parts, withMessages: chosen.withMessages))
            savingShown = true
        }
    }

    /// The day in a backup's name, as Android's `LocalDate.now()` writes it.
    private static func today() -> String {
        let d = LocalDate.now()
        return String(format: "%04d-%02d-%02d", d.year, d.month, d.day)
    }

    // MARK: - General

    /// iOS keeps an app's language in the phone's Settings, under the app: this opens it.
    private var languageRow: some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        } label: {
            row("globe", "settings_language", chevron: false, external: true) {
                Text(LocalizedStringKey(Bundle.main.preferredLocalizations.first == "ar"
                                        ? "settings_language_arabic" : "settings_language_english"))
            }
        }
        .accessibilityHint(Text("set_language_ios", tableName: "IOS"))
        .accessibilityIdentifier("setting-language")
    }

    // MARK: - Scanning

    @ViewBuilder
    private var scanning: some View {
        // Pulled down, the page reads what is new, as every tab does: the status at the
        // top says how that went, so no row of its own is needed for it.
        Section {
            NavigationLink(value: Page.captured) {
                row("tray.and.arrow.down", "set_capture", table: "IOS", chevron: false,
                    warning: model.captureHealth.needsLooking) {
                    Text(verbatim: Words.capture(model.captureHealth, last: lastCapture))
                }
            }
            .accessibilityIdentifier("setting-capture")
            Button { model.startSetup() } label: {
                row("checkmark.bubble", "set_teach") { Text("set_teach_short") }
            }
            .disabled(model.isScanning)
            .accessibilityIdentifier("setting-teach")
            Toggle(isOn: Binding(get: { model.scanOnLaunch }, set: { model.setScanOnLaunch($0) })) {
                switchLabel("arrow.triangle.2.circlepath", "set_scan_on_open", "set_scan_on_open_detail")
            }
            .accessibilityIdentifier("switch-scan-on-open")
            Toggle(isOn: Binding(get: { model.captureNotices }, set: { model.setCaptureNotices($0) })) {
                switchLabel("bell", "set_notices", detail: Words.string("set_notices_detail"), table: "IOS")
            }
            .accessibilityIdentifier("switch-notices")
            if model.captureNotices {
                NoticePermissionRow(showsAllowed: false)
            }
            Button { model.startScan(full: true) } label: {
                row("clock.arrow.circlepath", "set_rescan_all", chevron: false) { Text("set_rescan_detail_ios", tableName: "IOS") }
            }
            .disabled(model.isScanning)
            .accessibilityIdentifier("setting-rescan")
        } header: {
            Text("set_card_scanning")
        }
    }

    // MARK: - Money

    private var money: some View {
        Section {
            Button { model.tab = .accounts } label: {
                row("building.columns", "tab_accounts", table: "IOS") {
                    Text(verbatim: model.accounts.isEmpty ? Words.string("an_none_yet")
                         : Words.counted("count_accounts", model.accounts.count))
                }
            }
            .accessibilityIdentifier("setting-accounts")
            NavigationLink(value: Page.categories) {
                row("square.grid.2x2", "cats_title", chevron: false) {
                    Text(verbatim: model.rules.isEmpty ? Words.string("set_categories_detail")
                         : Words.counted("count_learned", model.rules.count))
                }
            }
            .accessibilityIdentifier("setting-categories")
            NavigationLink(value: Page.lists) {
                row("line.3.horizontal.decrease.circle", "set_lists", chevron: false) { Text("set_lists_detail") }
            }
            .accessibilityIdentifier("setting-lists")
            NavigationLink(value: Page.deleted) {
                row("trash", "set_deleted", chevron: false) { Text("set_deleted_detail") }
            }
            .accessibilityIdentifier("setting-deleted")
            Toggle(isOn: Binding(get: { model.budgetsOn }, set: { model.setBudgetsOn($0) })) {
                switchLabel("chart.bar.doc.horizontal", "budget_title",
                            model.budgetsOn && !model.budgets.isEmpty
                                ? Words.counted("count_plans", model.budgets.count) : Words.string("set_budget_detail"))
            }
            .accessibilityIdentifier("switch-budgets")
            Toggle(isOn: Binding(get: { model.goalsOn }, set: { model.setGoalsOn($0) })) {
                switchLabel("flag", "goals_title",
                            model.goalsOn && !model.goals.isEmpty
                                ? Words.counted("count_goals", model.goals.count) : Words.string("set_goals_detail"))
            }
            .accessibilityIdentifier("switch-goals")
            NavigationLink(value: Page.subscriptions) {
                row("repeat", "subs_title", table: "IOS", chevron: false) {
                    Text(verbatim: model.subscriptions.isEmpty ? Words.string("subs_detail")
                         : Words.counted("count_subscriptions", model.subscriptions.count))
                }
            }
            .accessibilityIdentifier("setting-subscriptions")
            Toggle(isOn: Binding(get: { model.autoConfirmOn }, set: { model.setAutoConfirm($0) })) {
                switchLabel("arrow.left.arrow.right", "set_confirm_transfers", "set_confirm_transfers_detail")
            }
            .accessibilityIdentifier("switch-confirm-transfers")
            Toggle(isOn: Binding(get: { model.smartRules }, set: { model.setSmartRules($0) })) {
                switchLabel("sparkles", "set_learn_corrections", "set_learn_detail")
            }
            .accessibilityIdentifier("switch-smart-rules")
        } header: {
            Text("set_card_money")
        }
    }

    // MARK: - Rows

    /// A row that opens something or does something once: an icon, the name, and under it
    /// what it is set to (Android's `NavRow`).
    private func row<Value: View>(_ symbol: String, _ title: String, table: String? = nil, chevron: Bool = true,
                                  external: Bool = false, warning: Bool = false,
                                  @ViewBuilder value: () -> Value) -> some View {
        HStack {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title), tableName: table).riyalFont(.body)
                    value()
                        .riyalFont(.footnote)
                        .foregroundStyle(warning ? colors.error : colors.onSurfaceVariant)
                }
            } icon: {
                Image(systemName: symbol).foregroundStyle(colors.primary)
            }
            Spacer(minLength: 0)
            if chevron || external {
                Image(systemName: external ? "arrow.up.forward" : "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .foregroundStyle(colors.onSurface)
        .contentShape(.rect)
    }

    /// A switch's label: its name and what it does (Android's `SwitchRow`).
    private func switchLabel(_ symbol: String, _ title: String, _ detail: String) -> some View {
        switchLabel(symbol, title, detail: Words.string(detail))
    }

    private func switchLabel(_ symbol: String, _ title: String, detail: String, table: String? = nil) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(title), tableName: table).riyalFont(.body)
                Text(verbatim: detail).riyalFont(.footnote).foregroundStyle(colors.onSurfaceVariant)
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(colors.primary)
        }
    }

    /// The demo's restore (`-RiyalOpen restore`, M18): a made-up backup offered as if it had
    /// been picked, once per launch.
    @MainActor private func offerDemoBackup() async {
        guard AppModel.demoOpens == "restore", !Self.demoBackupOffered else { return }
        Self.demoBackupOffered = true
        while !model.storeReady { try? await Task.sleep(for: .milliseconds(50)) }
        guard let file = AppModel.demoBackupFile() else { return }
        importer.offer = await model.openBackup(file)
    }

    @MainActor private static var demoBackupOffered = false

    private func readLastCapture() async {
        lastCapture = await model.lastShortcutMessage()?.capturedAtMillis
        await model.refreshCaptureHealth()
    }
}

/// What the app has actually done, before anything it can be told to do: Settings is where
/// people go to find out whether the thing is working (Android's `StatusCard`).
private struct SettingsStatus: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title2) private var badgeSize: CGFloat = 48

    var body: some View {
        let scan = model.scanState
        let running: (processed: Int, total: Int)? = {
            if case .running(let p, let t, _, _) = scan { return (p, t) }
            return nil
        }()
        let failed: Bool = { if case .failed = scan { return true } else { return false } }()
        let lastScanAt = model.prefs.lastScanAt
        let never = lastScanAt <= 0
        let behind = !never && model.newMessages > 0
        // One state, said once: the icon, the headline and the colour they share. Working
        // is the quiet case; only trouble takes a colour of its own.
        let symbol = running != nil ? "arrow.triangle.2.circlepath"
            : failed ? "exclamationmark.circle"
            : never ? "info.circle"
            : behind ? "envelope.badge"
            : "checkmark.circle"
        let (tone, onTone): (Color, Color) = failed ? (colors.errorContainer, colors.onErrorContainer)
            : (never || behind) && running == nil ? (colors.tertiaryContainer, colors.onTertiaryContainer)
            : (colors.primaryContainer, colors.onPrimaryContainer)

        // At the largest text sizes the badge goes over the words, which it left a column
        // two words wide.
        let head = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 14))

        VStack(alignment: .leading, spacing: 12) {
            head {
                Image(systemName: symbol)
                    .font(.title2.weight(.medium))
                    .foregroundStyle(onTone)
                    .frame(width: badgeSize, height: badgeSize)
                    .background(tone, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: running != nil ? Words.string("set_status_scanning")
                         : failed ? Words.string("set_status_failed")
                         : never ? Words.string("set_no_scan_yet")
                         : behind ? Words.counted("set_status_new_messages", model.newMessages)
                         : Words.string("set_status_up_to_date"))
                        .riyalFont(.headline, weight: 500)
                    Text(verbatim: running.map { $0.total > 0 ? Words.string("set_scan_progress", $0.processed, $0.total)
                                                 : Words.string("set_scan_starting") }
                         ?? (never ? Words.string("set_status_never_body")
                             : Words.string("set_last_scan", Words.relativeTime(lastScanAt))))
                        .riyalFont(.subheadline)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
            }
            if let running, running.total > 0 {
                ProgressView(value: Double(running.processed), total: Double(running.total))
            }
            if !never {
                // Side by side in equal shares when they fit, one under the other when not
                // (large text), never cut.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { tiles(whole: true) }
                    VStack(spacing: 8) { tiles(whole: false) }
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func tiles(whole: Bool) -> some View {
        tile("creditcard", model.countedTxns.count, Text("set_stat_records"), whole: whole)
        tile("building.columns", model.accounts.count, Text("set_stat_accounts"), whole: whole)
        // What the last scan read, which a usual scan keeps to the newest messages: named
        // as the last scan's, so a few beside many records doesn't look like a mistake.
        if let read = model.lastSummary?.scanned {
            tile("envelope.open", read, Text("set_stat_last_scan_read", tableName: "IOS"), whole: whole)
        }
    }

    /// One count under the status: the figure with its icon, and what it counts under it.
    /// `whole`: at its full width, for `ViewThatFits` to see whether three fit in a row.
    private func tile(_ symbol: String, _ count: Int, _ label: Text, whole: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.subheadline)
                    .foregroundStyle(colors.onSurfaceVariant)
                Text(verbatim: "\(count)").riyalFont(.title3, weight: 600).monospacedDigit().lineLimit(1)
            }
            label
                .riyalFont(.footnote)
                .foregroundStyle(colors.onSurfaceVariant)
                .lineLimit(1)
        }
        .fixedSize(horizontal: whole, vertical: false)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.surfaceContainerHighest, in: .rect(cornerRadius: 12))
    }
}
