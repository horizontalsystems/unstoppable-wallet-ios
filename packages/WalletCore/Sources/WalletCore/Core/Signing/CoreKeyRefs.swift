import HdWalletKit
import MarketKit

/// The keys the EVM chains, Tron and the Bitcoin family derive from an account. The other chains declare theirs through
/// `SigningCapability`.
public enum CoreKeyRefs {
    /// How many HD accounts of each Bitcoin-family coin and purpose have their extended public key stored up front.
    public static let bitcoinAccountCount: UInt32 = 10

    /// `EvmKit.Chain.coinType` of the mainnets, and of the BNB Smart Chain testnet.
    static let evmCoinTypes: [UInt32] = [60, 1]

    /// The key of an account that stores a raw secp256k1 private key.
    public static let secp256k1AccountKey = KeyRef(curve: .secp256k1, source: .accountKey)

    public static let tron = bip44Address(coinType: 195)

    /// `coinType` is the one of the `EvmKit.Chain`.
    public static func evm(coinType: UInt32) -> KeyRef {
        bip44Address(coinType: coinType)
    }

    /// m/purpose'/coin'/account'
    public static func bitcoinAccountPath(purpose: Purpose, coinType: UInt32, account: UInt32) -> [UInt32] {
        [KeyRef.hardened(purpose.rawValue), KeyRef.hardened(coinType), KeyRef.hardened(account)]
    }

    /// More than one for Bitcoin Cash, whose wallets exist under both.
    public static func bitcoinCoinTypes(blockchainType: BlockchainType) -> [UInt32] {
        switch blockchainType {
        case .bitcoin: return [0]
        case .litecoin: return [2]
        case .dash: return [5]
        case .bitcoinCash: return [145, 0]
        case .ecash: return [899]
        default: return []
        }
    }

    public static func bitcoinPurposes(blockchainType: BlockchainType) -> [Purpose] {
        switch blockchainType {
        case .bitcoin, .litecoin: return [.bip44, .bip49, .bip84, .bip86]
        case .bitcoinCash, .ecash, .dash: return [.bip44]
        default: return []
        }
    }

    /// The reference of the account-level key `m/purpose'/coin'/account'`; `nil` for an account that signs nothing on the
    /// Bitcoin-family chains, and for a master private key that does not open this purpose and coin type. An account-level
    /// private key has one key only, `secp256k1AccountKey`, whatever `account` is.
    public static func bitcoinAccountKey(accountType: AccountType, purpose: Purpose, coinType: UInt32, account: UInt32) -> KeyRef? {
        let path = bitcoinAccountPath(purpose: purpose, coinType: coinType, account: account)

        switch accountType {
        case .mnemonic:
            return .derived(curve: .secp256k1, path: path)
        case let .hdExtendedKey(key):
            guard case .private = key else {
                return nil
            }

            switch key.derivedType {
            case .master:
                let isOpened = bitcoinBlockchainTypes.contains {
                    bitcoinCoinTypes(blockchainType: $0).contains(coinType) && purposes(extendedKey: key, blockchainType: $0).contains(purpose)
                }
                return isOpened ? KeyRef(curve: .secp256k1, source: .extendedKeyChild(path: path)) : nil
            case .account:
                return secp256k1AccountKey
            case .bip32:
                return nil
            }
        default:
            return nil
        }
    }

    /// The key `…/(external ? 0 : 1)/index` below an account key made by `bitcoinAccountKey`.
    public static func bitcoinChildKey(accountKey: KeyRef, external: Bool, index: UInt32) -> KeyRef {
        let child = [external ? 0 : 1, index]

        switch accountKey.source {
        case let .derived(path, seed): return .derived(curve: accountKey.curve, path: path + child, seed: seed)
        case let .extendedKeyChild(path): return KeyRef(curve: accountKey.curve, source: .extendedKeyChild(path: path + child))
        case .accountKey: return KeyRef(curve: accountKey.curve, source: .extendedKeyChild(path: child))
        }
    }

    /// m/44'/coin'/0'/0/0
    private static func bip44Address(coinType: UInt32) -> KeyRef {
        .derived(curve: .secp256k1, path: bitcoinAccountPath(purpose: .bip44, coinType: coinType, account: 0) + [0, 0])
    }
}

extension CoreKeyRefs {
    /// The key the account signs with on an EVM chain of `coinType`, `nil` for an account that has none.
    static func evm(accountType: AccountType, coinType: UInt32) -> KeyRef? {
        switch accountType {
        case .mnemonic: return evm(coinType: coinType)
        case .evmPrivateKey: return secp256k1AccountKey
        default: return nil
        }
    }

    /// The key the account signs with on Tron, `nil` for an account that has none.
    static func tron(accountType: AccountType) -> KeyRef? {
        switch accountType {
        case .mnemonic: return tron
        case .trcPrivateKey: return secp256k1AccountKey
        default: return nil
        }
    }

    /// The public keys of the account for those of `blockchainTypes` that are core chains.
    static func publicKeyRequests(accountType: AccountType, blockchainTypes: [BlockchainType]) -> [PublicKeyRequest] {
        let hasEvm = blockchainTypes.contains { BuiltInDescriptors.byType[$0]?.family == BlockchainDescriptor.evmFamily }
        let hasTron = blockchainTypes.contains(.tron)

        switch accountType {
        case .mnemonic:
            var keys = [KeyRef]()
            if hasEvm {
                keys += evmCoinTypes.map { evm(coinType: $0) }
            }
            if hasTron {
                keys.append(tron)
            }

            let accountKeys = bitcoinAccountKeys(accountType: accountType, blockchainTypes: blockchainTypes) { bitcoinPurposes(blockchainType: $0) }

            return keys.map { PublicKeyRequest(key: $0, kind: .publicKey) } + accountKeys.map { PublicKeyRequest(key: $0, kind: .extendedPublicKey) }
        case .evmPrivateKey:
            return hasEvm ? [PublicKeyRequest(key: secp256k1AccountKey, kind: .publicKey)] : []
        case .trcPrivateKey:
            return hasTron ? [PublicKeyRequest(key: secp256k1AccountKey, kind: .publicKey)] : []
        case let .hdExtendedKey(key):
            return bitcoinAccountKeys(accountType: accountType, blockchainTypes: blockchainTypes) { purposes(extendedKey: key, blockchainType: $0) }
                .map { PublicKeyRequest(key: $0, kind: .extendedPublicKey) }
        case .passkeyOwned, .stellarSecretKey, .moneroMnemonic, .evmAddress, .tronAddress, .tonAddress, .solanaAddress, .stellarAccount, .xrpAddress,
             .nearAddress, .thorChainAddress, .mayaChainAddress, .btcAddress, .moneroWatchAccount, .zcashViewingKey:
            return []
        }
    }

    private static let bitcoinBlockchainTypes: [BlockchainType] = [.bitcoin, .litecoin, .dash, .bitcoinCash, .ecash]

    /// Without repetitions: Bitcoin Cash shares coin type 0 with Bitcoin, and an account-level key is the same for all.
    private static func bitcoinAccountKeys(accountType: AccountType, blockchainTypes: [BlockchainType], purposes: (BlockchainType) -> [Purpose]) -> [KeyRef] {
        var seen = Set<KeyRef>()

        return blockchainTypes.flatMap { blockchainType in
            purposes(blockchainType).flatMap { purpose in
                bitcoinCoinTypes(blockchainType: blockchainType).flatMap { coinType in
                    (0 ..< bitcoinAccountCount).compactMap { bitcoinAccountKey(accountType: accountType, purpose: purpose, coinType: coinType, account: $0) }
                }
            }
        }
        .filter { seen.insert($0).inserted }
    }

    /// The purposes an imported extended key opens, by the rule the Bitcoin plugin applies to its tokens.
    private static func purposes(extendedKey key: HDExtendedKey, blockchainType: BlockchainType) -> [Purpose] {
        switch blockchainType {
        case .bitcoin where !key.coinTypes.contains(.bitcoin), .litecoin where !key.coinTypes.contains(.litecoin): return []
        default: return bitcoinPurposes(blockchainType: blockchainType).filter { key.purposes.contains($0) }
        }
    }
}
