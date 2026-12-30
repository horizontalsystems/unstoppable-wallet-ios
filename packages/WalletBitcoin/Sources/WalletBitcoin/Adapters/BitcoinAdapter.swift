import BitcoinCore
import BitcoinKit
import HdWalletKit
import MarketKit
import RxSwift
import WalletCore

class BitcoinAdapter: BitcoinBaseAdapter {
    private static let networkType: BitcoinKit.Kit.NetworkType = .mainNet
    static let coinType: UInt32 = 0
    private let bitcoinKit: BitcoinKit.Kit

    init(wallet: Wallet, syncMode: BitcoinCore.SyncMode) throws {
        let logger = BitcoinPlugin.shared.logger.scoped(with: "BitcoinKit")

        guard let derivation = wallet.token.type.derivation else {
            throw AdapterError.wrongParameters
        }

        let purpose = derivation.purpose
        var publicKeySource: BitcoinPublicKeySource?

        switch try Self.kitKeys(account: wallet.account, purpose: purpose) {
        case let .source(source, inputSigner):
            bitcoinKit = try BitcoinKit.Kit(
                publicKeySource: source,
                inputSigner: inputSigner,
                purpose: purpose,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
            publicKeySource = source
        case let .accountKey(publicKey, inputSigner):
            bitcoinKit = try BitcoinKit.Kit(
                extendedKey: .public(key: publicKey),
                inputSigner: inputSigner,
                purpose: purpose,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        case let .watchKey(key):
            bitcoinKit = try BitcoinKit.Kit(
                extendedKey: key,
                purpose: purpose,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        case let .watchAddress(address, tokenType):
            guard let watchPurpose = tokenType.derivation?.purpose else {
                throw AdapterError.wrongParameters
            }

            bitcoinKit = try BitcoinKit.Kit(
                watchAddress: address,
                purpose: watchPurpose,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: Self.networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        }

        super.init(abstractKit: bitcoinKit, wallet: wallet, syncMode: syncMode, publicKeySource: publicKeySource)

        bitcoinKit.delegate = self
    }

    override var explorerTitle: String {
        "blockchair.com"
    }

    override func explorerUrl(transactionHash: String) -> String? {
        "https://blockchair.com/bitcoin/transaction/" + transactionHash
    }

    override func explorerUrl(address: String) -> String? {
        "https://blockchair.com/bitcoin/address/" + address
    }
}

extension BitcoinAdapter: ISendBitcoinAdapter {
    var blockchainType: BlockchainType {
        .bitcoin
    }
}

extension BitcoinAdapter {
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
            return try BitcoinKit.Kit.firstAddress(accountPublicKey: publicKey, purpose: purpose, networkType: networkType).stringValue
        case let .accountKey(publicKey, _):
            return try BitcoinKit.Kit.firstAddress(accountPublicKey: publicKey, purpose: purpose, networkType: networkType).stringValue
        case let .watchKey(key):
            return try BitcoinKit.Kit.firstAddress(extendedKey: key, purpose: purpose, networkType: networkType).stringValue
        case let .watchAddress(address, _):
            return address
        }
    }

    private static func kitKeys(account: Account, purpose: Purpose) throws -> BitcoinKitKeys {
        try BitcoinPlugin.shared.kitKeysProvider.keys(account: account, purpose: purpose, coinType: coinType, blockchainType: .bitcoin)
    }
}
