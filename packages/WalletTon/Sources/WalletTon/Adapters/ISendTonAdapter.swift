import TonKit
import TonSwift
import WalletCore

protocol ISendTonAdapter {
    func transferData(recipient: FriendlyAddress, amount: TonAdapter.SendAmount, comment: String?) throws -> TransferData
}
