import MarketKit
import SwiftUI

/// Supplies the fee settings screens of a plugin's blockchains.
public protocol FeeSettingsUI: ChainUI {
    /// The fee settings screen for a transaction service of the plugin's and the fee data its send handler gives;
    /// nil when either is not the plugin's. Asked before the plugin capabilities and the built-in screens.
    func feeSettingsView(transactionService: ITransactionService, feeData: FeeData, feeToken: Token, currency: Currency, feeTokenRate: Decimal?) -> AnyView?
}
