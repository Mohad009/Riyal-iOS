import Foundation
import RiyalEngine

/// Accounts' edits (Android's `saveAccount`, `mergeAccount`, `deleteAccount`), each logged
/// as the user's own doing.
extension AppModel {
    /// Adds the account, or saves it over the one with its id.
    func saveAccount(_ account: Account) {
        let existing = accounts.contains { $0.id == account.id }
        write { store in
            if existing { store.updateAccount(account) } else { store.addAccount(account) }
            Verbose.shared.ok(key: existing ? "log_account_updated" : "log_account_added",
                              account.displayName, Money.format(account.openingBalanceMinor, account.currency))
        }
    }

    /// The two were one account all along: `from` and its records fold into `into`.
    func mergeAccount(_ from: Account, into: Account) {
        write { store in
            store.mergeAccount(from.id, into: into.id)
            Verbose.shared.ok(key: "log_account_merged", from.displayName, into.displayName)
        }
    }

    /// Deletes it; its records are kept, detached, and it waits in Deleted to come back.
    func deleteAccount(_ id: String) {
        let name = accounts.first { $0.id == id }?.displayName ?? id
        write { store in
            store.deleteAccount(id)
            Verbose.shared.info(key: "log_account_deleted", name)
        }
    }

    /// A new account to fill in: no balance known yet, a colour of its own.
    func blankAccount() -> Account {
        Account(id: Account.ID_PREFIX + String(UUID().uuidString.lowercased().prefix(8)), name: "", bankName: "",
                last4: nil, currency: prefs.defaultCurrency, openingBalanceMinor: 0,
                openingAtMillis: Prefs.nowMillis(), color: Categories.PALETTE.randomElement() ?? 0,
                needsBalance: true)
    }

    /// The accounts `account` could be the same as: the others its bank texts about.
    static func mergeTargets(for account: Account, in accounts: [Account]) -> [Account] {
        let senders = Set(account.senderIds.map { $0.kTrim.lowercased() })
        return accounts.filter { other in
            other.id != account.id && !other.archived &&
                (other.senderIds.contains { senders.contains($0.kTrim.lowercased()) } ||
                    (!other.bankName.kIsBlank && other.bankName == account.bankName))
        }
    }
}
