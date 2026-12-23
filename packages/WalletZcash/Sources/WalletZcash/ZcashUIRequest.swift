import Foundation
import WalletCore
import ZODLSwiftWalletSDK

/// A screen the package asks the host to show. Delivered on the thread of the event that caused it.
public enum ZcashUIRequest {
    /// Transparent funds above the shielding threshold arrived. `sendData` shields the balance seen at that moment;
    /// `accountId` is the account whose wallet it is: the host shows the prompt only while that account is active.
    /// The host calls `onPresented`, from any thread, once it has handed the prompt over for presentation: only then is
    /// the balance recorded as offered. A request the host drops is offered again after the wallet's next sync.
    case shieldSuggested(sendData: SendData, accountId: String, onPresented: () -> Void)
    /// Orchard funds wait for the migration to Ironwood. At most once per adapter. `accountId` is the account whose
    /// wallet it is: the host shows the prompt only while that account is active.
    case migrationSuggested(sendData: SendData, accountId: String)
    /// The node screen's "add" was tapped.
    case addNodeRequested
    /// Resend of a failed outgoing transaction. `onSent` is called by the host after the send succeeds.
    case resendRequested(sendData: SendData, address: String, onSent: () -> Void)
}

extension ZcashPlugin {
    /// Shields `amount` ZEC of the transparent balance to `address`, the wallet's own unified address; to the shielded
    /// pool without a recipient when it is nil or does not parse.
    static func shieldSendData(amount: Decimal, address: String?) -> SendData {
        .zcashShield(amount: amount, recipient: address.flatMap { try? Recipient($0, network: ZcashAdapter.networkType) }, memo: nil)
    }
}
