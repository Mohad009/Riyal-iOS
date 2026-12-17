import RiyalEngine
import SwiftUI

/// Settings' Repair (Android's `RepairDialog`): the inbox read again into a copy, then
/// what that would change, and only on Repair does the copy take the store's place.
/// Reading changes nothing, so it starts on the tap that opens this; what the user is
/// asked is the change itself. Closing it, any way but by Repair, cancels (the sheet's
/// `onDismiss` in Settings).
struct RepairSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "wrench.and.screwdriver")
                    .font(.title2)
                    .foregroundStyle(colors.primary)
                Text(LocalizedStringKey(title)).riyalFont(.title2, weight: 500)
            }
            content
            Spacer(minLength: 0)
            buttons
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        // Once the copy is going in, it goes in.
        .interactiveDismissDisabled(model.repair == .applying)
        // Back to idle: repaired, or stopped by a failure the activity log explains.
        .onChange(of: model.repair) { _, state in
            if state == .idle { dismiss() }
        }
    }

    private var title: String {
        guard case .ready(let changes) = model.repair else { return "repair_title" }
        return changes.none ? "repair_none_title" : "repair_ready_title"
    }

    @ViewBuilder
    private var content: some View {
        switch model.repair {
        case .checking(let processed, let total, let noun):
            VStack(alignment: .leading, spacing: 12) {
                Text("repair_checking").riyalFont(.body)
                if total > 0 {
                    ProgressView(value: Double(min(processed, total)), total: Double(total))
                    Text(verbatim: Words.string("scan_progress", processed, total, Words.string(noun)))
                        .riyalFont(.footnote)
                        .foregroundStyle(colors.onSurfaceVariant)
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        case .ready(let changes):
            if changes.none {
                Text("repair_none_body").riyalFont(.body)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if changes.changed > 0 { line(Words.counted("repair_changed", changes.changed)) }
                        if changes.added > 0 { line(Words.counted("repair_added", changes.added)) }
                        if changes.removed > 0 { line(Words.counted("repair_removed", changes.removed)) }
                        if changes.reversed > 0 { line(Words.counted("repair_reversed", changes.reversed)) }
                        ForEach(Array(changes.accountsAdded.enumerated()), id: \.offset) { _, name in
                            line(Words.string("repair_account_added", name))
                        }
                        ForEach(Array(changes.accountsRemoved.enumerated()), id: \.offset) { _, name in
                            line(Words.string("repair_account_removed", name))
                        }
                        Text("repair_keeps")
                            .riyalFont(.footnote)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        case .applying, .idle:
            ProgressView().controlSize(.large).frame(maxWidth: .infinity)
        }
    }

    private func line(_ text: String) -> some View {
        Text(verbatim: text).riyalFont(.body)
    }

    @ViewBuilder
    private var buttons: some View {
        switch model.repair {
        case .ready(let changes) where !changes.none:
            VStack(spacing: 8) {
                Button { model.applyRepair() } label: {
                    Text("repair_apply").riyalFont(.headline, weight: 500).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                cancelButton
            }
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        case .ready:
            Button { dismiss() } label: {
                Text("action_close").riyalFont(.headline, weight: 500).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        case .checking:
            cancelButton
                .buttonBorderShape(.capsule)
                .controlSize(.large)
        case .applying, .idle:
            Button {} label: {
                Text("repair_apply").riyalFont(.headline, weight: 500).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .disabled(true)
        }
    }

    private var cancelButton: some View {
        Button { dismiss() } label: {
            Text("action_cancel").riyalFont(.headline, weight: 500).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}
