import RiyalEngine
import SwiftUI
import UIKit
import UserNotifications

/// Whether iOS lets Riyal show the capture notifications (M11), and the one way to change
/// that from here: ask (only until the user has answered), else open Riyal's page in the
/// iPhone's Settings. The screen showing it reads the answer again whenever Riyal comes
/// back to the front (`AppModel.refreshNoticeStatus`), since it can change there: a row
/// that may show nothing cannot run that itself.
struct NoticePermissionRow: View {
    /// Say so when notifications are allowed (Setup); Settings' switch says enough there.
    var showsAllowed = true

    @Environment(AppModel.self) private var model
    @Environment(\.riyal) private var colors
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            switch model.noticeStatus {
            case nil:
                EmptyView()
            case .some(.notDetermined):
                Button {
                    Task {
                        await CaptureNotifier.shared.ask()
                        await model.refreshNoticeStatus()
                    }
                } label: {
                    Label {
                        Text("notif_allow", tableName: "IOS").riyalFont(.body)
                    } icon: {
                        Image(systemName: "bell.badge").foregroundStyle(colors.primary)
                    }
                }
            case .some(.denied):
                Button {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("notif_off_title", tableName: "IOS").riyalFont(.body)
                            Text("notif_off_body", tableName: "IOS")
                                .riyalFont(.footnote)
                                .foregroundStyle(colors.onSurfaceVariant)
                        }
                    } icon: {
                        Image(systemName: "bell.slash").foregroundStyle(colors.error)
                    }
                }
            default:
                if showsAllowed {
                    Label {
                        Text("notif_on", tableName: "IOS").riyalFont(.body)
                    } icon: {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(colors.success)
                    }
                }
            }
        }
        .foregroundStyle(colors.onSurface)
    }
}
