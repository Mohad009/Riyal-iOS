import Foundation

/// What the app and its Home Screen widget share (M12): the App Group, the widget's kind,
/// and where the widget's snapshot (`WidgetSnapshot`) lives. Compiled into both targets.
enum WidgetShare {
    /// Must match `com.apple.security.application-groups` in `project.yml` for both targets.
    static let group = "group.com.mohad009.riyal"

    /// The widget's kind: the app reloads it by this name.
    static let kind = "RiyalSpending"

    /// The shared folder, or nil when iOS gives none: the group is missing from the
    /// signature (a sideload that dropped it). The app then writes nothing and the widget
    /// asks for the app to be opened.
    static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    static var snapshotFile: URL? {
        folder?.appending(path: "widget.json")
    }
}
