import Foundation
import RiyalEngine

/// Budgets and goals (Android's "budgets" and "goals" functions in `MainViewModel`): plans
/// for all of the money, kept on Home under the net.
extension AppModel {

    /// Saves a plan, new or changed; `copiedFrom` is the plan its caps were taken from.
    func saveBudget(_ plan: BudgetPlan, copiedFrom: BudgetPlan? = nil) {
        let before = plan.id.kIsBlank ? nil : budgets.first { $0.id == plan.id }
        let kept = before == nil
            ? BudgetPlan(id: BudgetPlan.ID_PREFIX + String(UUID().uuidString.lowercased().prefix(8)), label: plan.label,
                         startMillis: plan.startMillis, endExclusiveMillis: plan.endExclusiveMillis, lines: plan.lines)
            : plan
        write { store in
            let v = Verbose.shared
            if before == nil { _ = store.addBudget(kept) } else { store.updateBudget(kept) }
            if let from = copiedFrom {
                v.ok(key: "log_budget_copied", from.label, kept.label)
            } else if before == nil {
                v.ok(key: "log_budget_created", kept.label)
            }
            let old = before?.lines ?? [:]
            for (categoryId, minor) in kept.lines.sorted(by: { $0.key < $1.key }) where old[categoryId] != minor {
                v.info(key: "log_budget_set", Categories.byId(categoryId).name, minor)
            }
            for categoryId in old.keys.sorted() where kept.lines[categoryId] == nil {
                v.info(key: "log_budget_removed", Categories.byId(categoryId).name)
            }
        }
    }

    func deleteBudget(_ id: String) {
        let label = budgets.first { $0.id == id }?.label ?? id
        write { store in
            store.deleteBudget(id)
            Verbose.shared.info(key: "log_budget_deleted", label)
        }
    }

    func saveGoal(_ goal: Goal) {
        var kept = goal
        if kept.id.kIsBlank { kept.id = Goal.ID_PREFIX + String(UUID().uuidString.lowercased().prefix(8)) }
        let saved = kept
        write { store in
            store.saveGoal(saved)
            Verbose.shared.ok(key: "log_goal_saved", saved.name, Money.format(saved.targetMinor, saved.currency))
        }
    }

    func deleteGoal(_ id: String) {
        let name = goals.first { $0.id == id }?.name ?? id
        write { store in
            store.deleteGoal(id)
            Verbose.shared.info(key: "log_goal_deleted", name)
        }
    }
}
