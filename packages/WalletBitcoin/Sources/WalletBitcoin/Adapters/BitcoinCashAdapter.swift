import BitcoinCashKit
import BitcoinCore
import HdWalletKit
import MarketKit
import RxSwift
import WalletCore

class BitcoinCashAdapter: BitcoinBaseAdapter {
    private let bitcoinCashKit: BitcoinCashKit.Kit

    init(wallet: Wallet, syncMode: BitcoinCore.SyncMode) throws {
        let coinType = try Self.coinType(tokenType: wallet.token.type)
        let networkType: BitcoinCashKit.Kit.NetworkType = .mainNet(coinType: coinType)
        let logger = BitcoinPlugin.shared.logger.scoped(with: "BitcoinCashKit")
        var publicKeySource: BitcoinPublicKeySource?

        switch try Self.kitKeys(account: wallet.account, coinType: coinType) {
        case let .source(source, inputSigner):
            bitcoinCashKit = try BitcoinCashKit.Kit(
                publicKeySource: source,
                inputSigner: inputSigner,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
            publicKeySource = source
        case let .accountKey(publicKey, inputSigner):
            bitcoinCashKit = try BitcoinCashKit.Kit(
                extendedKey: .public(key: publicKey),
                inputSigner: inputSigner,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        case let .watchKey(key):
            bitcoinCashKit = try BitcoinCashKit.Kit(
                extendedKey: key,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: networkType,
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: logger
            )
        case let .watchAddress(address, tokenType):
            bitcoinCashKit = try BitcoinCashKit.Kit(
                watchAddress: address,
                walletId: wallet.account.id,
                syncMode: syncMode,
                networkType: .mainNet(coinType: Self.coinType(tokenType: tokenType)),
                confirmationsThreshold: Self.confirmationsThreshold,
                logger: nil
            )
        }

        super.init(abstractKit: bitcoinCashKit, wallet: wallet, syncMode: syncMode, publicKeySource: publicKeySource)

        bitcoinCashKit.delegate = self
    }

    override var explorerTitle: String {
        "blockchair.com"
    }

    override func explorerUrl(transactionHash: String) -> String? {
        "https://blockchair.com/bitcoin-cash/transaction/" + transactionHash
    }

    override func explorerUrl(address: String) -> String? {
        "https://blockchair.com/bitcoin-cash/address/" + address
    }
}

extension BitcoinCashAdapter: ISendBitcoinAdapter {
    var blockchainType: BlockchainType {
        .bitcoinCash
    }
}

extension BitcoinCashAdapter {
    static func clear(except excludedWalletIds: [String]) throws {
        try Kit.clear(exceptFor: excludedWalletIds)
    }

    /// Throws while the public key of the account is not stored; reading it has then been started.
    static func firstAddress(account: Account, tokenType: TokenType) throws -> String {
        let coinType = try coinType(tokenType: tokenType)
        return try firstAddress(keys: kitKeys(account: account, coinType: coinType), coinType: coinType)
    }

    static func firstAddress(keys: BitcoinKitKeys, coinType: BitcoinCashKit.CoinType) throws -> String {
        let networkType: BitcoinCashKit.Kit.NetworkType = .mainNet(coinType: coinType)

        switch keys {
        case let .source(source, _):
            guard let publicKey = source.accountPublicKey(account: 0) else {
                throw BitcoinCore.PublicKeySourceError.accountPublicKeyNotAvailable(account: 0)
            }
            return try BitcoinCashKit.Kit.firstAddress(accountPublicKey: publicKey, networkType: networkType).stringValue
        case let .accountKey(publicKey, _):
            return try BitcoinCashKit.Kit.firstAddress(accountPublicKey: publicKey, networkType: networkType).stringValue
        case let .watchKey(key):
            return try BitcoinCashKit.Kit.firstAddress(extendedKey: key, networkType: networkType).stringValue
        case let .watchAddress(address, _):
            return address
        }
    }

    private static func coinType(tokenType: TokenType) throws -> BitcoinCashKit.CoinType {
        switch tokenType.bitcoinCashCoinType {
        case .type0: return .type0
        case .type145: return .type145
        case nil: throw AdapterError.wrongParameters
        }
    }

    private static func kitKeys(account: Account, coinType: BitcoinCashKit.CoinType) throws -> BitcoinKitKeys {
        try BitcoinPlugin.shared.kitKeysProvider.keys(account: account, purpose: .bip44, coinType: coinType.rawValue, blockchainType: .bitcoinCash)
    }
}
