import Foundation
import MarketKit

/// The addresses the user's other wallets have for a coin, offered as recipients on the address page. Every address
/// comes from `DestinationHelper`; this type only decides which wallets and which kind of Zcash address to ask for
enum OtherWalletAddresses {
    /// Why the address page was opened. Passed by each entry point, since several swap flows reach the page as a
    /// send. A caller that does not say gets `.swap`: a transparent Zcash address, never a shielded one by accident
    enum Purpose {
        case send
        case swap
    }

    /// A swap route's Zcash recipient rule, as `USwapZcashAddressPolicy` reads it. Built only by
    /// `USwapMultiSwapProvider.zcashRecipientRule(quote:tokenIn:tokenOut:)`
    struct ZcashRecipientRule: Equatable {
        let kind: ZcashAddressKind
        let acceptsTransparent: Bool

        /// The filter a recipient page applies for this rule
        var parserFilter: AddressParserFactory.ParserFilter? {
            USwapZcashAddressPolicy.recipientParserFilter(kind: kind, acceptsTransparent: acceptsTransparent)
        }
    }

    struct Item: Identifiable, Equatable {
        let accountId: String
        let name: String
        let address: String

        var id: String {
            accountId
        }
    }

    /// The Zcash address kinds to try for a wallet, in order of preference; empty means the wallet gets no row.
    /// A send offers the shielded address; a swap the kind its route's rule takes (transparent when no rule is
    /// known), never `.shielded`, which is a Sapling address for a viewing key. The page's parser filter then drops
    /// what the page itself would refuse
    static func zcashKinds(purpose: Purpose, rule: ZcashRecipientRule?, parserFilter: AddressParserFactory.ParserFilter?) -> [DestinationHelper.ZcashKind] {
        var kinds: [DestinationHelper.ZcashKind]

        switch purpose {
        case .send:
            kinds = [.shielded]
        case .swap:
            switch rule.map({ ($0.kind, $0.acceptsTransparent) }) {
            case .none, (.transparent, true)?:
                kinds = [.transparent]
            case (.transparent, false)?:
                kinds = []
            case (.unified, false)?:
                kinds = [.unified]
            case (.unified, true)?:
                kinds = [.unified, .transparent]
            }
        }

        switch parserFilter {
        case .none:
            return kinds
        case .transparentOnly:
            kinds.removeAll { $0 != .transparent }

            if kinds.isEmpty, purpose == .send {
                kinds = [.transparent]
            }
        case .shieldedOnly:
            kinds.removeAll { $0 == .transparent }

            if kinds.isEmpty, purpose == .swap, rule == nil {
                kinds = [.unified]
            }
        }

        return kinds
    }

    /// Whether a swap route with `rule` takes `address` as its recipient, by the policy's own check of a typed one.
    /// No rule known: anything
    static func accepts(_ address: String, rule: ZcashRecipientRule?) -> Bool {
        guard let rule else {
            return true
        }

        return (try? USwapZcashAddressPolicy.validateRecipient(address, kind: rule.kind, acceptsTex: false, acceptsTransparent: rule.acceptsTransparent)) != nil
    }

    /// The user's wallets other than the active one, each with its name as read now; read on the main thread
    static func otherAccounts() -> [(account: Account, name: String)] {
        let activeAccountId = Core.shared.accountManager.activeAccount?.id

        return Core.shared.accountManager.accounts
            .filter { $0.id != activeAccountId }
            .map { (account: $0, name: $0.name) }
    }

    /// Drops wallets without an address and those whose address is the sender's own (a second wallet on the same
    /// seed), then sorts by wallet name
    static func items(candidates: [(accountId: String, name: String, address: String?)], excluding fromAddress: String?) -> [Item] {
        let excluded = fromAddress?.lowercased()

        return candidates
            .compactMap { candidate -> Item? in
                guard let address = candidate.address, !address.isEmpty, address.lowercased() != excluded else {
                    return nil
                }

                return Item(accountId: candidate.accountId, name: candidate.name, address: address)
            }
            .sorted { lhs, rhs in
                let lhsName = lhs.name.lowercased()
                let rhsName = rhs.name.lowercased()

                return lhsName != rhsName ? lhsName < rhsName : lhs.accountId < rhs.accountId
            }
    }

    /// Resolves the addresses one wallet after another; called off the main thread, since a seed wallet's first Zcash
    /// derivation of the session prepares an SDK database on disk. `accounts` are the wallets to try (the active one
    /// excluded), each with its name as read on the main thread
    static func items(
        token: Token,
        accounts: [(account: Account, name: String)],
        fromAddress: String?,
        purpose: Purpose,
        zcashRule: ZcashRecipientRule?,
        parserFilter: AddressParserFactory.ParserFilter?
    ) async -> [Item] {
        var candidates = [(accountId: String, name: String, address: String?)]()

        for (account, name) in accounts where account.type.supports(token: token) {
            guard !Task.isCancelled else {
                return []
            }

            let address = await address(token: token, account: account, purpose: purpose, zcashRule: zcashRule, parserFilter: parserFilter)
            candidates.append((accountId: account.id, name: name, address: address))
        }

        return items(candidates: candidates, excluding: fromAddress)
    }

    private static func address(
        token: Token,
        account: Account,
        purpose: Purpose,
        zcashRule: ZcashRecipientRule?,
        parserFilter: AddressParserFactory.ParserFilter?
    ) async -> String? {
        guard token.blockchainType == .zcash else {
            return try? await DestinationHelper.resolveDestination(token: token, account: account).address
        }

        for kind in zcashKinds(purpose: purpose, rule: zcashRule, parserFilter: parserFilter) {
            guard let address = try? await DestinationHelper.resolveDestination(token: token, account: account, zcash: kind).address else {
                continue
            }

            // a swap offers only what the route's rule takes when typed
            if purpose == .send || accepts(address, rule: zcashRule) {
                return address
            }
        }

        return nil
    }
}
