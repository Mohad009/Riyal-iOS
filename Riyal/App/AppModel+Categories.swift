import Foundation
import RiyalEngine

/// Custom categories (Android's "categories" functions in `MainViewModel`): made, changed
/// and deleted on the Categories page.
extension AppModel {

    func addCategory(_ name: String, income: Bool, color: Int32, icon: String) {
        let trimmed = name.kTrim
        let side = AppStrings().string(income ? "log_word_in" : "log_word_out", [])
        write { store in
            _ = store.addCategory(trimmed, income: income, color: color, icon: icon)
            Verbose.shared.ok(key: "log_category_added", trimmed, side)
        }
    }

    func updateCategory(_ id: String, name: String, color: Int32, icon: String) {
        let trimmed = name.kTrim
        write { store in
            store.updateCategory(id, name: trimmed, color: color, icon: icon)
            Verbose.shared.info(key: "log_category_updated", trimmed)
        }
    }

    /// Its records go back to the side's default category.
    func deleteCategory(_ id: String) {
        let name = Categories.byId(id).name
        write { store in
            store.deleteCategory(id)
            Verbose.shared.info(key: "log_category_deleted", name)
        }
    }
}
