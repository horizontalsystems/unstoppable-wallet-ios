import BitcoinCore
import Combine
import MarketKit
import WalletCore

class BtcBlockchainManager {
    static let blockchainTypes: [BlockchainType] = [
        .bitcoin,
        .bitcoinCash,
        .ecash,
        .litecoin,
        .dash,
    ]

    static let allowedRbfBlockchainTypes: [BlockchainType] = [
        .bitcoin,
        .litecoin,
    ]

    // stored records: the keys must not change
    private static let keyRestoreMode = "btc-restore"
    private static let keyTransactionSortMode = "btc-transaction-sort"
    private static let keyTransactionRbf = "btc-transaction-rbf"

    private let marketKit: MarketKit.Kit
    private let storage: BlockchainSettingsStorage

    private let restoreModeUpdatedSubject = PassthroughSubject<BlockchainType, Never>()

    let allBlockchains: [Blockchain]

    init(marketKit: MarketKit.Kit, storage: BlockchainSettingsStorage) {
        self.marketKit = marketKit
        self.storage = storage

        do {
            allBlockchains = try marketKit.blockchains(uids: Self.blockchainTypes.map(\.uid))
        } catch {
            allBlockchains = []
        }
    }

    private func fastestSyncMode(blockchainType: BlockchainType) -> BtcRestoreMode {
        blockchainType.supports(restoreMode: .blockchair) ? .blockchair : .hybrid
    }
}

extension BtcBlockchainManager {
    func blockchain(token: Token) -> Blockchain? {
        allBlockchains.first(where: { token.blockchain == $0 })
    }

    var restoreModeUpdatedPublisher: AnyPublisher<BlockchainType, Never> {
        restoreModeUpdatedSubject.eraseToAnyPublisher()
    }

    func restoreMode(blockchainType: BlockchainType) -> BtcRestoreMode {
        storage.value(blockchainType: blockchainType, key: Self.keyRestoreMode).flatMap { BtcRestoreMode(rawValue: $0) } ?? fastestSyncMode(blockchainType: blockchainType)
    }

    func syncMode(blockchainType: BlockchainType, accountOrigin: AccountOrigin) -> BitcoinCore.SyncMode {
        let _restoreMode = accountOrigin == .created
            ? fastestSyncMode(blockchainType: blockchainType)
            : restoreMode(blockchainType: blockchainType)

        switch _restoreMode {
        case .blockchair: return .blockchair
        case .hybrid: return .api
        case .blockchain: return .full
        }
    }

    func save(restoreMode: BtcRestoreMode, blockchainType: BlockchainType) {
        // the emission restarts the adapters of the emitted blockchain, whichever family it is of
        guard Self.blockchainTypes.contains(blockchainType) else {
            return
        }

        storage.save(value: restoreMode.rawValue, blockchainType: blockchainType, key: Self.keyRestoreMode)
        restoreModeUpdatedSubject.send(blockchainType)
    }

    func transactionSortMode(blockchainType: BlockchainType) -> TransactionDataSortMode {
        storage.value(blockchainType: blockchainType, key: Self.keyTransactionSortMode).flatMap { TransactionDataSortMode(rawValue: $0) } ?? .shuffle
    }

    func transactionRbfEnabled(blockchainType: BlockchainType) -> Bool {
        storage.value(blockchainType: blockchainType, key: Self.keyTransactionRbf).flatMap { Bool($0) } ?? true
    }

    func transactionRbfAllowed(blockchainType: BlockchainType) -> Bool {
        Self.allowedRbfBlockchainTypes.contains(blockchainType)
    }

    func save(transactionSortMode: TransactionDataSortMode, blockchainType: BlockchainType) {
        storage.save(value: transactionSortMode.rawValue, blockchainType: blockchainType, key: Self.keyTransactionSortMode)
    }

    func save(rbfEnabled: Bool, blockchainType: BlockchainType) {
        storage.save(value: String(rbfEnabled), blockchainType: blockchainType, key: Self.keyTransactionRbf)
    }
}

extension BtcBlockchainManager {
    var backup: [BtcRestoreModeBackup] {
        Self.blockchainTypes.map {
            BtcRestoreModeBackup(
                blockchainTypeUid: $0.uid,
                restoreMode: restoreMode(blockchainType: $0).rawValue,
                sortMode: transactionSortMode(blockchainType: $0).rawValue
            )
        }
    }

    func restore(backup: [BtcRestoreModeBackup]) {
        for backup in backup {
            let type = BlockchainType(uid: backup.blockchainTypeUid)
            guard Self.blockchainTypes.contains(type) else {
                continue
            }

            if let mode = BtcRestoreMode(rawValue: backup.restoreMode) {
                save(restoreMode: mode, blockchainType: type)
            }
            if let mode = TransactionDataSortMode(rawValue: backup.sortMode) {
                save(transactionSortMode: mode, blockchainType: type)
            }
        }
    }
}
