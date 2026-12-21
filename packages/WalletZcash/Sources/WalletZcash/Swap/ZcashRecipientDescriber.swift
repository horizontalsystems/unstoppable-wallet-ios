import Foundation
import WalletCore
import ZODLSwiftWalletSDK

/// What the SDK reads from a typed Zcash recipient, for the swap route checks.
enum ZcashRecipientDescriber {
    static func describe(_ address: String, network: NetworkType = ZcashAdapter.networkType) -> SwapRecipientDescription? {
        guard let recipient = try? Recipient(address, network: network) else {
            return nil
        }

        switch recipient {
        case .transparent: return SwapRecipientDescription(kind: .transparent)
        case .tex: return SwapRecipientDescription(kind: .tex)
        case .sapling: return SwapRecipientDescription(kind: .sapling)
        case let .unified(unifiedAddress):
            // No swap route pays a post-quantum receiver: such an address reads as one the SDK cannot describe,
            // so the route check refuses it instead of leaving the decision to the provider.
            if ZcashQuantumSafe.isPostQuantumTransparent(recipient, networkType: network) {
                return nil
            }
            let receivers = (try? unifiedAddress.availableReceiverTypecodes()).map { Set($0.compactMap(receiver(typecode:))) }
            return SwapRecipientDescription(kind: .unified, receivers: receivers)
        }
    }

    private static func receiver(typecode: UnifiedAddress.ReceiverTypecodes) -> String? {
        switch typecode {
        case .p2pkh, .p2sh: ZcashReceiver.transparent.rawValue
        case .sapling: ZcashReceiver.sapling.rawValue
        case .orchard: ZcashReceiver.orchard.rawValue
        case .unknown, .postQuantumTransparent: nil
        }
    }
}
