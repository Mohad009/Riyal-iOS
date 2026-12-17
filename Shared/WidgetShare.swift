import Foundation

/// What the app and its Home Screen widget share (M12): the App Group, the widget's kind,
/// and where the widget's snapshot (`WidgetSnapshot`) lives. Compiled into both targets.
enum WidgetShare {
    /// The group as `project.yml` names it for both targets.
    static let builtGroup = "group.com.mohad009.riyal"

    /// The widget's kind: the app reloads it by this name.
    static let kind = "RiyalSpending"

    /// The group this install was signed with. A sideload on a free Apple ID may rename it
    /// (the new owner's own prefix or suffix), and asking iOS for the built name then gets
    /// nothing: the widget only ever said to open Riyal (M17). So the groups the install
    /// was signed with come first, from SideStore's and AltStore's `ALTAppGroups` and the
    /// embedded provisioning profile, and the first iOS opens a folder for is the one.
    static let group: String = candidates.first { container($0) != nil } ?? builtGroup

    /// The shared folder, or nil when iOS gives none: the group is missing from the
    /// signature (a sideload that dropped it). The app then writes nothing and the widget
    /// asks for the app to be opened.
    static var folder: URL? {
        container(group)
    }

    static var snapshotFile: URL? {
        folder?.appending(path: "widget.json")
    }

    /// Whether the widget can be given figures, for Settings › Live capture and the log.
    enum Reach: Equatable {
        /// The folder opens, under the group's built name or a sideload's own.
        case reachable(renamed: Bool)
        /// No group this install was signed with opens a folder.
        case unreachable
    }

    static var reach: Reach {
        folder == nil ? .unreachable : .reachable(renamed: group != builtGroup)
    }

    /// The groups this install was signed with, as far as the bundle tells, then the built
    /// name; each once.
    static var candidates: [String] {
        var out: [String] = []
        for g in sideloadGroups + profileGroups + [builtGroup] where !out.contains(g) {
            out.append(g)
        }
        return out
    }

    private static func container(_ group: String) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    /// SideStore and AltStore write the renamed groups into the Info.plist.
    private static var sideloadGroups: [String] {
        Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
    }

    /// The groups in the bundle's `embedded.mobileprovision`: a signed (CMS) wrapper round
    /// a plain XML property list, read between its first `<?xml` and its `</plist>`.
    private static var profileGroups: [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any]
        else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }
}
