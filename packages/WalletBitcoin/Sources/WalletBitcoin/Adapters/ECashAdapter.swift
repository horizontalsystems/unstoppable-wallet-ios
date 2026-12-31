import BitcoinCore
import ECashKit
import Foundation
import HdWalletKit
import MarketKit
import RxSwift
import WalletCore

class ECashAdapter: BitcoinBaseAdapter {
    private static let networkType: ECashKit.Kit.NetworkType = .mainNet
    static let coinType: UInt32 = 899
    override var coinRate: Decimal {
        100
    } // pow(10,2)

    private let eCashKit: ECashKit.Kit

    init(wallet: Wallet, syncMode: BitcoinCore.SyncMode) throws {
        let logger = BitcoinPlugin.shared.logger.scoped(with: "ECashKit")

        var publicKeySource: BitcoinPublicKeySource?

        switch try Self.kitKeys(account: wallet.account) {
        case let .source(source, inputSigner):
            eCashKit = try ECashKit.Kit(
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
            eCashKit = try ECashKit.Kit(
                extendedKey: .public(key: publicKey),
                inputSigner: inputSigner,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        case let .watchKey(key):
            eCashKit = try ECashKit.Kit(
                extendedKey: key,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        case let .watchAddress(address, _):
            eCashKit = try ECashKit.Kit(
                watchAddress: address,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        }

        super.init(abstractKit: eCashKit, wallet: wallet, syncMode: syncMode, publicKeySource: publicKeySource)

        eCashKit.delegate = self
    }

    override var explorerTitle: String {
        "blockchair.com"
    }

    override func explorerUrl(transactionHash: String) -> String? {
        "https://blockchair.com/ecash/transaction/" + transactionHash
    }

    override func explorerUrl(address: String) -> String? {
        "https://blockchair.com/ecash/address/" + address
    }
}

extension ECashAdapter: ISendBitcoinAdapter {
    var blockchainType: BlockchainType {
        .ecash
    }
}

extension ECashAdapter {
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
            return try ECashKit.Kit.firstAddress(accountPublicKey: publicKey, networkType: networkType).stringValue
        case let .accountKey(publicKey, _):
            return try ECashKit.Kit.firstAddress(accountPublicKey: publicKey, networkType: networkType).stringValue
        case let .watchKey(key):
            return try ECashKit.Kit.firstAddress(extendedKey: key, networkType: networkType).stringValue
        case let .watchAddress(address, _):
            return address
        }
    }

    private static func kitKeys(account: Account) throws -> BitcoinKitKeys {
        try BitcoinPlugin.shared.kitKeysProvider.keys(account: account, purpose: .bip44, coinType: coinType, blockchainType: .ecash)
    }
}
