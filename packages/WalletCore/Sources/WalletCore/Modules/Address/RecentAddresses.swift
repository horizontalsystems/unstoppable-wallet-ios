import Foundation

/// The rows of the Recents tab on the address page. A row's label is derived on every build, never stored, so it
/// follows contact and wallet renames and deletions
enum RecentAddresses {
    struct Item: Identifiable, Equatable {
        let address: String
        let name: String?
        let kind: Kind

        var id: String {
            address.lowercased()
        }
    }

    enum Kind: Equatable {
        case contact
        case wallet
        case address
    }

    /// `addresses` arrive newest first; their order is kept and a repeated address (in any case) keeps only its first,
    /// newest, row. An address is labelled by the contact that has it, else by the wallet that has it, else not at all.
    /// A contact without a name does not count
    static func items(addresses: [String], contacts: [(name: String?, address: String)], wallets: [(name: String, address: String)]) -> [Item] {
        var contactNames = [String: String]()
        for contact in contacts {
            guard let name = contact.name, !name.isEmpty else {
                continue
            }

            let key = contact.address.lowercased()
            if contactNames[key] == nil {
                contactNames[key] = name
            }
        }

        var walletNames = [String: String]()
        for wallet in wallets {
            let key = wallet.address.lowercased()
            if walletNames[key] == nil {
                walletNames[key] = wallet.name
            }
        }

        var seen = Set<String>()
        var items = [Item]()

        for address in addresses {
            let key = address.lowercased()

            guard !address.isEmpty, seen.insert(key).inserted else {
                continue
            }

            if let name = contactNames[key] {
                items.append(Item(address: address, name: name, kind: .contact))
            } else if let name = walletNames[key] {
                items.append(Item(address: address, name: name, kind: .wallet))
            } else {
                items.append(Item(address: address, name: nil, kind: .address))
            }
        }

        return items
    }
}
