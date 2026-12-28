import Combine
import MarketKit
import WalletCore

/// The restore source of each Bitcoin-family blockchain, for the host's settings screens. Creating it has no side
/// effect.
public final class BitcoinRestoreSettingsService {
    private let blockchainManager: BtcBlockchainManager

    init(blockchainManager: BtcBlockchainManager) {
        self.blockchainManager = blockchainManager
    }
}

public extension BitcoinRestoreSettingsService {
    /// The family's blockchains.
    var blockchains: [Blockchain] {
        blockchainManager.allBlockchains
    }

    /// The family's blockchain the token is on; nil for a token of another family.
    func blockchain(token: Token) -> Blockchain? {
        blockchainManager.blockchain(token: token)
    }

    /// The sources the blockchain can restore from, in display order.
    func supportedModes(blockchainType: BlockchainType) -> [BtcRestoreMode] {
        BtcRestoreMode.allCases.filter { blockchainType.supports(restoreMode: $0) }
    }

    func restoreMode(blockchainType: BlockchainType) -> BtcRestoreMode {
        blockchainManager.restoreMode(blockchainType: blockchainType)
    }

    /// Stores the source and restarts the sync of the restored wallets on the blockchain. A blockchain outside the
    /// family, or a source the blockchain does not support, is ignored.
    func save(restoreMode: BtcRestoreMode, blockchainType: BlockchainType) {
        guard supportedModes(blockchainType: blockchainType).contains(restoreMode) else {
            return
        }

        blockchainManager.save(restoreMode: restoreMode, blockchainType: blockchainType)
    }

    /// Emits the blockchain whose source was saved, on the thread of the save.
    var updatedPublisher: AnyPublisher<BlockchainType, Never> {
        blockchainManager.restoreModeUpdatedPublisher
    }
}
