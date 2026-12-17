import RiyalEngine
import SwiftUI
import UIKit
import TipKit

/// A record in a list that can change it (Android's `SwipeableTxnRow`): tapped, it opens the
/// record sheet; dragged right it archives (or brings back from the archive), dragged left
/// it is removed. Screen directions in both languages, as on Android, so the swipe tip's
/// words hold in Arabic too. A swipe only uncovers its button; nothing happens until that
/// is tapped. Shared by every list that draws one, so each says and does the same thing.
struct SwipeableTxnRow: View {
    let txn: Txn
    var archived = false
    var showDate = true
    var showAccount = true
    let onOpen: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let rtl = direction == .rightToLeft
        Button(action: onOpen) {
            TxnRow(txn: txn, accounts: model.accounts, showDate: showDate, showAccount: showAccount,
                   reversed: model.reversed[txn.id] != nil, moneyBack: model.moneyBack.contains(txn.id))
        }
        .foregroundStyle(colors.onSurface)
        .swipeActions(edge: rtl ? .trailing : .leading, allowsFullSwipe: false) {
            Button {
                SwipeTip().invalidate(reason: .actionPerformed)
                model.archive(txn, !archived)
            } label: {
                Label {
                    Text(archived ? "row_unarchive" : "row_archive")
                } icon: {
                    Image(systemName: archived ? "tray.and.arrow.up" : "archivebox")
                }
            }
            .tint(colors.primary)
        }
        .swipeActions(edge: rtl ? .leading : .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                SwipeTip().invalidate(reason: .actionPerformed)
                model.remove(txn)
            } label: {
                Label { Text(LocalizedStringKey(AppModel.removeLabel(txn))) } icon: { Image(systemName: "trash") }
            }
        }
        // A long press: the same actions, plus the ones a swipe has no room for.
        .contextMenu {
            Button(action: onOpen) {
                Label { Text("action_edit") } icon: { Image(systemName: "pencil") }
            }
            Button {
                UIPasteboard.general.string = Money.format(txn.amountMinor, txn.currency)
            } label: {
                Label { Text("row_copy_amount", tableName: "IOS") } icon: { Image(systemName: "doc.on.doc") }
            }
            Button {
                model.archive(txn, !archived)
            } label: {
                Label {
                    Text(archived ? "row_unarchive" : "row_archive")
                } icon: {
                    Image(systemName: archived ? "tray.and.arrow.up" : "archivebox")
                }
            }
            Divider()
            Button(role: .destructive) {
                model.remove(txn)
            } label: {
                Label { Text(LocalizedStringKey(AppModel.removeLabel(txn))) } icon: { Image(systemName: "trash") }
            }
        }
    }
}
