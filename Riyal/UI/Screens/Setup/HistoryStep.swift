import RiyalEngine
import SwiftUI
import UniformTypeIdentifiers

/// The setup's first step on iOS: bring in the bank messages the user already has. iPhone
/// has no inbox Riyal may read, so history comes from an Android Riyal backup, an export
/// of one bank's chat, or messages pasted; or the user carries on and starts from what the
/// Shortcut hands over next.
struct SetupHistoryStep: View {
    let onContinue: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors

    private enum Picking { case backup, export }
    @State private var picking: Picking?
    @State private var offer: BackupImport.Offer?
    @State private var exportFile: URL?
    @State private var pasting = false
    /// What was brought in so far, one line each.
    @State private var results: [String] = []
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("history_title", tableName: "IOS").riyalFont(.title2, weight: 500)
                    Text("history_body", tableName: "IOS")
                        .riyalFont(.subheadline)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 8, trailing: 4))
            }
            Section {
                option("arrow.down.doc", "history_backup_title", "history_backup_detail") { picking = .backup }
                option("doc.text", "history_export_title", "history_export_detail") { picking = .export }
                option("doc.on.clipboard", "history_paste_title", "history_paste_detail") { pasting = true }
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
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .fileImporter(
            isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }),
            allowedContentTypes: picking == .backup ? [.json, .data] : [.commaSeparatedText, .plainText, .text]
        ) { result in
            let mode = picking
            picking = nil
            guard case .success(let url) = result else { return }
            switch mode {
            case .backup:
                Task {
                    if let opened = await model.openBackup(url) { offer = opened } else { problem = Words.string("history_failed") }
                }
            case .export:
                exportFile = url
            case nil:
                break
            }
        }
        .sheet(item: Binding(get: { offer.map(OfferBox.init) }, set: { offer = $0?.offer })) { box in
            BackupOfferSheet(offer: box.offer) { parts in
                offer = nil
                Task {
                    if await model.importBackup(box.offer, parts: parts) {
                        results.append(Words.string("history_added", Words.counted("count_messages", box.offer.messages.count)))
                    } else {
                        problem = Words.string("history_failed")
                    }
                }
            }
        }
        .sheet(item: Binding(get: { exportFile.map(FileBox.init) }, set: { exportFile = $0?.url })) { box in
            SenderSheet { sender in
                exportFile = nil
                Task {
                    switch await model.importExport(box.url, sender: sender) {
                    case .success(let added):
                        results.append(Words.string("history_added", Words.counted("count_messages", added.added)))
                    case .failure(.csv(.noColumns)):
                        problem = Words.string("history_csv_columns")
                    case .failure(.csv(.unknownDates(let sample))):
                        problem = Words.string("history_csv_dates", sample)
                    case .failure:
                        problem = Words.string("history_failed")
                    }
                }
            }
        }
        .sheet(isPresented: $pasting) {
            PasteSheet { added in
                pasting = false
                var line = Words.string("history_added", Words.counted("count_messages", added.added))
                if added.skipped > 0 {
                    line += " · " + Words.string("history_skipped", Words.counted("count_messages", added.skipped))
                }
                results.append(line)
            }
        }
        .alert(Text(verbatim: problem ?? ""), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button(role: .cancel) { problem = nil } label: { Text("action_got_it") }
        }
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
                } header: {
                    Text("history_sender", tableName: "IOS")
                }
                Section {
                    DatePicker(selection: $date, in: ...Date(), displayedComponents: .date) {
                        Text("history_date", tableName: "IOS")
                    }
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
