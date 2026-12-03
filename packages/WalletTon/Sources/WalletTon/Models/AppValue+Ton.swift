import Foundation
import TonKit
import WalletCore

extension AppValue {
    /// A jetton the coin list does not know: named and coded as the jetton reports itself, with no "no cap" amount.
    /// Its id is the jetton master's address in raw form, prefixed with the chain so it never equals another chain's
    /// asset.
    init(jetton: Jetton, value: Decimal) {
        self.init(assetId: "ton:" + jetton.address.toRaw(), name: jetton.name, code: jetton.symbol, decimals: jetton.decimals, unlimitedValue: nil, value: value)
    }
}
