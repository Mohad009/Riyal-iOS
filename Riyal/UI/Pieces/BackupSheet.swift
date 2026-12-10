import RiyalEngine
import SwiftUI

/// What to save in a backup (Android's backup dialog): each part on or off, and whether
/// the message text goes with the records. Save hands the choice on; the save sheet
/// itself comes after.
struct BackupSheet: View {
    let onSave: (Set<Backup.Part>, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.riyal) private var colors
    @State private var parts: Set<Backup.Part>
    @State private var withMessages: Bool

    init(parts: Set<Backup.Part>, withMessages: Bool, onSave: @escaping (Set<Backup.Part>, Bool) -> Void) {
        self.onSave = onSave
        _parts = State(initialValue: parts)
        _withMessages = State(initialValue: withMessages)
    }

    /// Message text is in the records and in what was dismissed; a file of categories
    /// alone has none to leave out.
    private var holdsMessages: Bool { parts.contains(.RECORDS) || parts.contains(.LISTS) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("backup_save_intro")
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                }
                Section {
                    ForEach(Backup.Part.allCases, id: \.self) { part in
                        Toggle(isOn: Binding(get: { parts.contains(part) },
                                             set: { if $0 { parts.insert(part) } else { parts.remove(part) } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(LocalizedStringKey(part.label)).riyalFont(.body)
                                Text(LocalizedStringKey(part.detail))
                                    .riyalFont(.footnote)
                                    .foregroundStyle(colors.onSurfaceVariant)
                            }
                        }
                    }
                }
                if holdsMessages {
                    Section {
                        Toggle(isOn: $withMessages) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("set_backup_messages").riyalFont(.body)
                                Text("set_backup_messages_detail")
                                    .riyalFont(.footnote)
                                    .foregroundStyle(colors.onSurfaceVariant)
                            }
                        }
                        // iPhone has no inbox to read the messages again from, so records
                        // saved without them can't be rebuilt (CLAUDE.md, "Backups bring
                        // their messages").
                        if !withMessages && parts.contains(.RECORDS) {
                            Label { Text("backup_no_text_ios", tableName: "IOS") } icon: {
                                Image(systemName: "exclamationmark.triangle.fill")
                            }
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onErrorContainer)
                            .listRowBackground(colors.errorContainer)
                        }
                    }
                }
            }
            .navigationTitle(Text("backup_save_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Text("action_cancel") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { onSave(parts, withMessages) } label: { Text("action_save") }
                        .disabled(parts.isEmpty)
                }
            }
        }
    }
}
