import Foundation
import MarketKit
import WalletCore

/// A bond, an unbond or a whitelist request of a RUNE wallet.
struct ThorChainBondSendPayload: ChainSendPayload {
    let token: Token
    let kind: Kind

    enum Kind {
        case bond(nodeAddress: String, amount: Decimal)
        /// `shownBond`: the bond the form showed, when the user asked for all of it; nil for a part. Nothing is signed once
        /// the bond differs from it.
        case unbond(nodeAddress: String, amount: Decimal, shownBond: Decimal?)
        /// `cost` goes to RUNEBond's fixed address; `memo` is the request.
        case whitelistRequest(nodeAddress: String, memo: String, cost: Decimal)
    }
}

extension SendData {
    var thorChainBondPayload: ThorChainBondSendPayload? {
        guard case let .chain(payload) = self else {
            return nil
        }

        return payload as? ThorChainBondSendPayload
    }
}
