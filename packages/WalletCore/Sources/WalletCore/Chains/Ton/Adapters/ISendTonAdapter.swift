import TonKit
import TonSwift

protocol ISendTonAdapter {
    func transferData(recipient: FriendlyAddress, amount: TonAdapter.SendAmount, comment: String?) throws -> TransferData
}
