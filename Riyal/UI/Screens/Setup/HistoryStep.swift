import Observation
import RiyalEngine
import SwiftUI
import UniformTypeIdentifiers

/// The setup's first step on iOS: bring in the bank messages the user already has. iPhone
/// has no inbox Riyal may read, so history comes from an Android Riyal backup, an export
/// of one bank's chat, or messages pasted; or the user carries on and starts from what the
/// Shortcut hands over next.
struct SetupHistoryStep: View {
    let onContinue: () -> Void

    @Environment(\.riyal) private var colors
    @State private var importer = HistoryImporter()
    /// What was brought in so far, one line each.
    @State private var results: [String] = []

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("history_title", tableName: "IOS").riyalFont(.title2, weight: 700)
                    Text("history_body", tableName: "IOS")
                        .riyalFont(.subheadline)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            }
            Section {
                HistoryOptionRows(importer: importer)
            }
            if !results.isEmpty {
                Section {
                    ForEach(results.indices, id: \.self) { i in
                        Label {
                            Text(verbatim: results[i]).riyalFont(.subheadline)
                        } icon: {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(colors.success)
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: onContinue) {
                Text("setup_continue")
                    .riyalFont(.headline, weight: 500)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .padding(.horizontal, .cardMargin)
            .padding(.vertical, 12)
            .background(.bar)
            .accessibilityIdentifier("setup-continue")
        }
        .historyImport(importer) { results.append($0) }
    }
}

/// Which of the ways in is open: a file being picked, a backup's parts, an export's
/// sender, the paste sheet, or what went wrong. Shared by Setup's first step and Settings.
@MainActor
@Observable
final class HistoryImporter {
    enum Picking { case backup, export }
    /// The file picker is open for this. The picker clears it as it closes, which is
    /// before it hands over the file, so what the file is for is kept in `pickedFor`.
    var picking: Picking? {
        didSet { if let picking { pickedFor = picking } }
    }
    /// What the last file picked is for; outlives the picker closing.
    private(set) var pickedFor: Picking = .backup
    var offer: BackupImport.Offer?
    var exportFile: URL?
    var pasting = false
    /// What a paste brought in, said once its sheet has gone: said while it closes, the scan
    /// sheet Settings opens next clashed with its closing and the notice was lost.
    var pasted: String?
    var problem: String?
}

/// The three ways in, as list rows: an Android backup, an export file, messages pasted.
/// What they open comes from `historyImport(_:onAdded:)` on the list.
struct HistoryOptionRows: View {
    let importer: HistoryImporter

    @Environment(\.riyal) private var colors

    var body: some View {
        option("arrow.down.doc", "history_backup_title", "history_backup_detail") { importer.picking = .backup }
        option("doc.text", "history_export_title", "history_export_detail") { importer.picking = .export }
        option("doc.on.clipboard", "history_paste_title", "history_paste_detail") { importer.pasting = true }
    }

    private func option(_ symbol: String, _ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(colors.primary)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(title), tableName: "IOS").riyalFont(.body, weight: 500)
                    Text(LocalizedStringKey(detail), tableName: "IOS")
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                Spacer()
                Image(systemName: "chevron.forward")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
            }
            .foregroundStyle(colors.onSurface)
        }
    }
}

extension View {
    /// The file picker, sheets and alert behind `HistoryOptionRows`. `onAdded` gets one
    /// line saying what came in, each time something does.
    func historyImport(_ importer: HistoryImporter, onAdded: @escaping (String) -> Void) -> some View {
        modifier(HistoryImport(importer: importer, onAdded: onAdded))
    }
}

private struct HistoryImport: ViewModifier {
    @Bindable var importer: HistoryImporter
    let onAdded: (String) -> Void

    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: Binding(get: { importer.picking != nil }, set: { if !$0 { importer.picking = nil } }),
                allowedContentTypes: importer.pickedFor == .backup ? [.json, .data] : [.commaSeparatedText, .plainText, .text]
            ) { result in
                // `picking` is already nil here: SwiftUI closes the picker first.
                importer.picking = nil
                guard case .success(let url) = result else { return }
                switch importer.pickedFor {
                case .backup:
                    Task {
                        if let opened = await model.openBackup(url) {
                            importer.offer = opened
                        } else {
                            importer.problem = Words.string("history_failed")
                        }
                    }
                case .export:
                    importer.exportFile = url
                }
            }
            .sheet(item: Binding(get: { importer.offer.map(OfferBox.init) }, set: { importer.offer = $0?.offer })) { box in
                BackupOfferSheet(offer: box.offer) { parts in
                    importer.offer = nil
                    Task {
                        if await model.importBackup(box.offer, parts: parts) {
                            onAdded(Words.string("history_added", Words.counted("count_messages", box.offer.messages.count)))
                        } else {
                            importer.problem = Words.string("history_failed")
                        }
                    }
                }
            }
            .sheet(item: Binding(get: { importer.exportFile.map(FileBox.init) }, set: { importer.exportFile = $0?.url })) { box in
                SenderSheet { sender in
                    importer.exportFile = nil
                    Task {
                        switch await model.importExport(box.url, sender: sender) {
                        case .success(let added):
                            onAdded(Words.string("history_added", Words.counted("count_messages", added.added)))
                        case .failure(.csv(.noColumns)):
                            importer.problem = Words.string("history_csv_columns")
                        case .failure(.csv(.unknownDates(let sample))):
                            importer.problem = Words.string("history_csv_dates", sample)
                        case .failure:
                            importer.problem = Words.string("history_failed")
                        }
                    }
                }
            }
            .sheet(isPresented: $importer.pasting, onDismiss: {
                if let line = importer.pasted {
                    importer.pasted = nil
                    onAdded(line)
                }
            }) {
                PasteSheet { added in
                    var line = Words.string("history_added", Words.counted("count_messages", added.added))
                    if added.skipped > 0 {
                        line += " · " + Words.string("history_skipped", Words.counted("count_messages", added.skipped))
                    }
                    importer.pasted = line
                    importer.pasting = false
                }
            }
            .alert(Text(verbatim: importer.problem ?? ""),
                   isPresented: Binding(get: { importer.problem != nil }, set: { if !$0 { importer.problem = nil } })) {
                Button(role: .cancel) { importer.problem = nil } label: { Text("action_got_it") }
            }
    }
}

private struct OfferBox: Identifiable {
    let offer: BackupImport.Offer
    var id: String { "\(offer.json.count)-\(offer.records)" }
}

private struct FileBox: Identifiable {
    let url: URL
    var id: URL { url }
}

/// What is in a backup, each part to bring in or leave (Android's import sheet).
private struct BackupOfferSheet: View {
    let offer: BackupImport.Offer
    let onImport: (Set<Backup.Part>) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.riyal) private var colors
    @State private var parts: Set<Backup.Part>

    init(offer: BackupImport.Offer, onImport: @escaping (Set<Backup.Part>) -> Void) {
        self.offer = offer
        self.onImport = onImport
        _parts = State(initialValue: Set(Backup.Part.allCases.filter { (offer.contents[$0] ?? 0) > 0 }))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("backup_import_intro")
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                    if offer.textMissing && parts.contains(.RECORDS) {
                        Label { Text("history_text_missing", tableName: "IOS") } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                        }
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onErrorContainer)
                        .listRowBackground(colors.errorContainer)
                    }
                }
                Section {
                    ForEach(Backup.Part.allCases, id: \.self) { part in
                        let count = offer.contents[part] ?? 0
                        Toggle(isOn: Binding(get: { parts.contains(part) },
                                             set: { if $0 { parts.insert(part) } else { parts.remove(part) } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: Words.string("backup_part_count", Words.string(part.label), count))
                                    .riyalFont(.body)
                                Text(LocalizedStringKey(part.detail))
                                    .riyalFont(.footnote)
                                    .foregroundStyle(colors.onSurfaceVariant)
                            }
                        }
                        .disabled(count == 0)
                    }
                }
            }
            .navigationTitle(Text("backup_import_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { onImport(parts) } label: { Text("backup_import_action") }
                        .disabled(parts.isEmpty)
                }
            }
        }
    }
}

/// Who sent the messages in an export file: one bank's chat, so one name.
private struct SenderSheet: View {
    let onDone: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var sender = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(text: $sender) { Text("history_sender_hint", tableName: "IOS") }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("history_sender", tableName: "IOS")
                }
            }
            .navigationTitle(Text("history_export_title", tableName: "IOS"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { onDone(sender.kTrim) } label: { Text("history_add", tableName: "IOS") }
                        .disabled(sender.kIsBlank)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// Messages pasted: the sender and a date once, then the messages, a blank line between
/// each. Says how many it found as they are pasted, and leaves out those already in.
private struct PasteSheet: View {
    let onDone: (AppModel.Added) -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.riyal) private var colors
    @State private var sender = ""
    @State private var date = Date()
    @State private var text = ""
    @State private var adding = false

    var body: some View {
        let found = Paste.blocks(text).count
        NavigationStack {
            Form {
                Section {
                    TextField(text: $sender) { Text("history_sender_hint", tableName: "IOS") }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("paste-sender")
                } header: {
                    Text("history_sender", tableName: "IOS")
                }
                Section {
                    DatePicker(selection: $date, in: ...Date(), displayedComponents: .date) {
                        Text("history_date", tableName: "IOS")
                    }
                    .latinDigits()
                }
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 220)
                        .riyalFont(.subheadline)
                        .overlay(alignment: .topLeading) {
                            if text.isEmpty {
                                Text("history_paste_here", tableName: "IOS")
                                    .riyalFont(.subheadline)
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                    .accessibilityIdentifier("paste-text")
                } footer: {
                    if found > 0 {
                        Text(verbatim: Words.string("history_found", Words.counted("count_messages", found)))
                    }
                }
            }
            .navigationTitle(Text("history_paste_title", tableName: "IOS"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        adding = true
                        Task {
                            let added = await model.paste(text, sender: sender.kTrim, date: date)
                            onDone(added)
                        }
                    } label: { Text("history_add", tableName: "IOS") }
                        .disabled(sender.kIsBlank || found == 0 || adding)
                }
            }
        }
    }
}
