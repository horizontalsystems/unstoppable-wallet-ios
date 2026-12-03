import Foundation
import StellarKit
import WalletCore

extension AppValue {
    /// A Stellar asset the coin list does not know: named by its code, with the network's 7 decimals and its largest
    /// amount as the "no cap" trust line limit. Its id is the asset's, prefixed with the chain so it never equals
    /// another chain's asset.
    init(asset: StellarKit.Asset, value: Decimal) {
        self.init(assetId: "stellar:" + asset.id, name: asset.code, code: asset.code, decimals: 7, unlimitedValue: StellarAdapter.maxValue, value: value)
    }
}
