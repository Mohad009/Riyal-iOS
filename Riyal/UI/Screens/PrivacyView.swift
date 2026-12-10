import SwiftUI

/// Settings › Privacy: what Riyal sees, where it keeps it, and that nothing goes online.
/// iOS only: Android says this in its onboarding and its SMS permission; on iPhone the
/// Shortcut is the only way in, which is worth saying plainly once more.
struct PrivacyView: View {
    @Environment(\.riyal) private var colors

    private struct Part: Identifiable {
        let symbol: String
        let title: String
        let body: String
        var id: String { title }
    }

    private let parts = [
        Part(symbol: "message", title: "privacy_sees_title", body: "privacy_sees_body"),
        Part(symbol: "iphone", title: "privacy_keeps_title", body: "privacy_keeps_body"),
        Part(symbol: "wifi.slash", title: "privacy_online_title", body: "privacy_online_body"),
        Part(symbol: "square.and.arrow.up", title: "privacy_leaves_title", body: "privacy_leaves_body"),
    ]

    var body: some View {
        List {
            ForEach(parts) { part in
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(LocalizedStringKey(part.title), tableName: "IOS").riyalFont(.headline, weight: 600)
                        Text(LocalizedStringKey(part.body), tableName: "IOS")
                            .riyalFont(.subheadline)
                            .foregroundStyle(colors.onSurfaceVariant)
                    }
                    .padding(.vertical, 4)
                } icon: {
                    Image(systemName: part.symbol).foregroundStyle(colors.primary)
                }
            }
        }
        .navigationTitle(Text("privacy_title", tableName: "IOS"))
    }
}
