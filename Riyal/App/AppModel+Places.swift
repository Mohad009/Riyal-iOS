import Foundation
import RiyalEngine

/// Analysis's Places edits (Android's `mergePlaces`, `renamePlace`, `separatePlace`): one
/// shop the bank names by branch made one place, its name changed, a name taken back out.
/// The records are never touched; only `Store.placeGroups` changes, keyed as rules are, so
/// a rescan keeps every merge.
extension AppModel {
    func mergePlaces(_ keys: Set<String>, _ name: String) {
        let trimmed = name.kTrim
        write { store in
            store.mergePlaces(keys, trimmed)
            Verbose.shared.info(key: "log_places_merged", trimmed)
        }
    }

    func renamePlace(_ id: String, _ name: String) {
        let trimmed = name.kTrim
        write { store in
            store.renamePlace(id, trimmed)
            Verbose.shared.info(key: "log_place_renamed", trimmed)
        }
    }

    func separatePlace(_ id: String, member: String, memberName: String, placeName: String) {
        write { store in
            store.separatePlace(id, member)
            Verbose.shared.info(key: "log_place_separated", memberName, placeName)
        }
    }
}
