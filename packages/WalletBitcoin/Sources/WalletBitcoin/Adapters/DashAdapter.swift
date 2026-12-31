import BitcoinCore
import DashKit
import Foundation
import HdWalletKit
import HsToolKit
import MarketKit
import RxSwift
import WalletCore

class DashAdapter: BitcoinBaseAdapter {
    static let networkType: DashKit.Kit.NetworkType = .mainNet
    static let coinType: UInt32 = 5
    private let feeRate = 1

    private let dashKit: DashKit.Kit

    init(wallet: Wallet, syncMode: BitcoinCore.SyncMode) throws {
        let logger = BitcoinPlugin.shared.logger.scoped(with: "DashKit")

        var publicKeySource: BitcoinPublicKeySource?

        switch try Self.kitKeys(account: wallet.account) {
        case let .source(source, inputSigner):
            dashKit = try DashKit.Kit(
                publicKeySource: source,
                inputSigner: inputSigner,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
            publicKeySource = source
        case let .accountKey(publicKey, inputSigner):
            dashKit = try DashKit.Kit(
                extendedKey: .public(key: publicKey),
                inputSigner: inputSigner,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        case let .watchKey(key):
            dashKit = try DashKit.Kit(
                extendedKey: key,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        case let .watchAddress(address, _):
            dashKit = try DashKit.Kit(
                watchAddress: address,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        }

        super.init(abstractKit: dashKit, wallet: wallet, syncMode: syncMode, publicKeySource: publicKeySource)

        dashKit.delegate = self
    }

    override var explorerTitle: String {
        "blockchair.com"
    }

    override func explorerUrl(transactionHash: String) -> String? {
        "https://blockchair.com/dash/transaction/" + transactionHash
    }

    override func explorerUrl(address: String) -> String? {
        "https://blockchair.com/dash/address/" + address
    }
}

extension DashAdapter: DashKitDelegate {
    func transactionsUpdated(inserted: [DashTransactionInfo], updated: [DashTransactionInfo]) {
        var records = [BitcoinTransactionRecord]()

        for info in inserted {
            records.append(transactionRecord(fromTransaction: info))
        }
        for info in updated {
            records.append(transactionRecord(fromTransaction: info))
        }

        transactionRecordsSubject.onNext(records)
    }
}

extension DashAdapter: ISendBitcoinAdapter {
    var blockchainType: BlockchainType {
        .dash
    }
}

extension DashAdapter {
    static func clear(except excludedWalletIds: [String]) throws {
        try Kit.clear(exceptFor: excludedWalletIds)
    }

    /// Throws while the public key of the account is not stored; reading it has then been started.
    static func firstAddress(account: Account) throws -> String {
        try firstAddress(keys: kitKeys(account: account))
    }

    static func firstAddress(keys: BitcoinKitKeys) throws -> String {
        switch keys {
        case let .source(source, _):
            guard let publicKey = source.accountPublicKey(account: 0) else {
                throw BitcoinCore.PublicKeySourceError.accountPublicKeyNotAvailable(account: 0)
            }
            return try DashKit.Kit.firstAddress(accountPublicKey: publicKey, networkType: networkType).stringValue
        case let .accountKey(publicKey, _):
            return try DashKit.Kit.firstAddress(accountPublicKey: publicKey, networkType: networkType).stringValue
        case let .watchKey(key):
            return try DashKit.Kit.firstAddress(extendedKey: key, networkType: networkType).stringValue
        case let .watchAddress(address, _):
            return address
        }
    }

    private static func kitKeys(account: Account) throws -> BitcoinKitKeys {
        try BitcoinPlugin.shared.kitKeysProvider.keys(account: account, purpose: .bip44, coinType: coinType, blockchainType: .dash)
    }
}
