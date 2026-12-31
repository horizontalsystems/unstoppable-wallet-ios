import BitcoinCore
import Foundation
import HdWalletKit
import LitecoinKit
import MarketKit
import RxSwift
import WalletCore

class LitecoinAdapter: BitcoinBaseAdapter {
    private static let networkType: LitecoinKit.Kit.NetworkType = .mainNet
    static let coinType: UInt32 = 2
    private let litecoinKit: LitecoinKit.Kit

    init(wallet: Wallet, syncMode: BitcoinCore.SyncMode) throws {
        let logger = BitcoinPlugin.shared.logger.scoped(with: "LitecoinKit")

        let hasher: (Data) -> Data = { data in
            let params = LitecoinKit.Kit.defaultScryptParams

            let result = try? BackupCryptoHelper.makeScrypt(
                pass: data,
                salt: data,
                dkLen: params.length,
                N: params.N,
                r: params.r,
                p: params.p
            )
            return result ?? Data()
        }

        guard let derivation = wallet.token.type.derivation else {
            throw AdapterError.wrongParameters
        }

        let purpose = derivation.purpose
        var publicKeySource: BitcoinPublicKeySource?

        switch try Self.kitKeys(account: wallet.account, purpose: purpose) {
        case let .source(source, inputSigner):
            litecoinKit = try LitecoinKit.Kit(
                publicKeySource: source,
                inputSigner: inputSigner,
                purpose: purpose,
                walletId: wallet.account.id,
                syncMode: syncMode,
                hasher: hasher,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
            publicKeySource = source
        case let .accountKey(publicKey, inputSigner):
            litecoinKit = try LitecoinKit.Kit(
                extendedKey: .public(key: publicKey),
                inputSigner: inputSigner,
                purpose: purpose,
                walletId: wallet.account.id,
                syncMode: syncMode,
                hasher: hasher,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        case let .watchKey(key):
            litecoinKit = try LitecoinKit.Kit(
                extendedKey: key,
                purpose: purpose,
                walletId: wallet.account.id,
                syncMode: syncMode,
                hasher: hasher,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        case let .watchAddress(address, tokenType):
            guard let watchPurpose = tokenType.derivation?.purpose else {
                throw AdapterError.wrongParameters
            }

            litecoinKit = try LitecoinKit.Kit(
                watchAddress: address,
                purpose: watchPurpose,
                walletId: wallet.account.id,
                syncMode: syncMode,
                hasher: hasher,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        }

        super.init(abstractKit: litecoinKit, wallet: wallet, syncMode: syncMode, publicKeySource: publicKeySource)

        litecoinKit.delegate = self
    }

    override var explorerTitle: String {
        "blockchair.com"
    }

    override func explorerUrl(transactionHash: String) -> String? {
        "https://blockchair.com/litecoin/transaction/" + transactionHash
    }

    override func explorerUrl(address: String) -> String? {
        "https://blockchair.com/litecoin/address/" + address
    }
}

extension LitecoinAdapter: ISendBitcoinAdapter {
    var blockchainType: BlockchainType {
        .litecoin
    }
}

extension LitecoinAdapter {
    static func clear(except excludedWalletIds: [String]) throws {
        try Kit.clear(exceptFor: excludedWalletIds)
    }

    /// Throws while the public key of the account is not stored; reading it has then been started.
    static func firstAddress(account: Account, tokenType: TokenType) throws -> String {
        guard let derivation = tokenType.derivation else {
            throw AdapterError.wrongParameters
        }

        return try firstAddress(keys: kitKeys(account: account, purpose: derivation.purpose), purpose: derivation.purpose)
    }

    static func firstAddress(keys: BitcoinKitKeys, purpose: Purpose) throws -> String {
        switch keys {
        case let .source(source, _):
            guard let publicKey = source.accountPublicKey(account: 0) else {
                throw BitcoinCore.PublicKeySourceError.accountPublicKeyNotAvailable(account: 0)
            }
            return try LitecoinKit.Kit.firstAddress(accountPublicKey: publicKey, purpose: purpose, networkType: networkType).stringValue
        case let .accountKey(publicKey, _):
            return try LitecoinKit.Kit.firstAddress(accountPublicKey: publicKey, purpose: purpose, networkType: networkType).stringValue
        case let .watchKey(key):
            return try LitecoinKit.Kit.firstAddress(extendedKey: key, purpose: purpose, networkType: networkType).stringValue
        case let .watchAddress(address, _):
            return address
        }
    }

    private static func kitKeys(account: Account, purpose: Purpose) throws -> BitcoinKitKeys {
        try BitcoinPlugin.shared.kitKeysProvider.keys(account: account, purpose: purpose, coinType: coinType, blockchainType: .litecoin)
    }
}
