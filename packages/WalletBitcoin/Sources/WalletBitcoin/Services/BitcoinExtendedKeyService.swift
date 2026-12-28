import BitcoinCashKit
import BitcoinKit
import DashKit
import Foundation
import HdWalletKit
import LitecoinKit
import WalletCore

/// The key an extended key screen shows.
public enum BitcoinExtendedKeyMode: Sendable {
    case bip32RootKey
    case accountExtendedPrivateKey
    case accountExtendedPublicKey
}

/// A blockchain an account extended key is derived for.
public enum BitcoinExtendedKeyBlockchain: Equatable, Sendable {
    case bitcoin
    case bitcoinCash
    case litecoin
    case dash

    public var title: String {
        switch self {
        case .bitcoin: return "Bitcoin"
        case .bitcoinCash: return "Bitcoin Cash"
        case .litecoin: return "Litecoin"
        case .dash: return "Dash"
        }
    }

    fileprivate var extendedKeyCoinType: HDExtendedKeyVersion.ExtendedKeyCoinType {
        switch self {
        case .bitcoin, .bitcoinCash, .dash: return .bitcoin
        case .litecoin: return .litecoin
        }
    }

    fileprivate var coinType: UInt32 {
        switch self {
        case .bitcoin: return BitcoinKit.MainNet().coinType
        case .bitcoinCash: return BitcoinCashKit.MainNet().coinType
        case .litecoin: return LitecoinKit.MainNet().coinType
        case .dash: return DashKit.MainNet().coinType
        }
    }
}

/// Derives the extended key of an account for the chosen derivation, blockchain and account index. It holds the
/// account's key material and `key` may be a private key: the host never logs, stores or sends either. Meant for the
/// main thread.
public final class BitcoinExtendedKeyService {
    public let mode: BitcoinExtendedKeyMode
    private let accountType: AccountType

    public private(set) var derivation: MnemonicDerivation = .bip44
    private var selectedBlockchain: BitcoinExtendedKeyBlockchain = .bitcoin
    private var selectedAccount: Int = 0

    init(mode: BitcoinExtendedKeyMode, accountType: AccountType) {
        self.mode = mode
        self.accountType = accountType

        syncDerivation()
    }

    /// The modes the account has a key for.
    static func modes(accountType: AccountType) -> Set<BitcoinExtendedKeyMode> {
        switch accountType {
        case .mnemonic:
            return [.bip32RootKey, .accountExtendedPrivateKey, .accountExtendedPublicKey]
        case let .hdExtendedKey(key):
            guard case .private = key else {
                return [.accountExtendedPublicKey]
            }

            switch key.derivedType {
            case .master: return [.bip32RootKey, .accountExtendedPrivateKey, .accountExtendedPublicKey]
            default: return [.accountExtendedPrivateKey, .accountExtendedPublicKey]
            }
        default:
            return []
        }
    }

    private func syncDerivation() {
        switch accountType {
        case let .hdExtendedKey(key):
            let derivations = key.purposes.map(\.mnemonicDerivation)
            if !derivations.contains(derivation) {
                derivation = derivations[0]
            }
        default: ()
        }

        syncBlockchain()
    }

    private func syncBlockchain() {
        if !supportedBlockchains.contains(selectedBlockchain) {
            selectedBlockchain = supportedBlockchains[0]
        }
    }

    /// Whether the key is derived from a root key, so the blockchain and the account index apply.
    private var derivedFromRoot: Bool {
        switch mode {
        case .bip32RootKey: return false
        case .accountExtendedPrivateKey, .accountExtendedPublicKey:
            switch accountType {
            case .mnemonic: return true
            case let .hdExtendedKey(extendedKey):
                switch extendedKey.derivedType {
                case .master: return true
                default: return false
                }
            default: return false
            }
        }
    }

    private func key(rootKey: HDPrivateKey) -> String? {
        let keychain = HDKeychain(privateKey: rootKey)

        switch mode {
        case .bip32RootKey:
            return rootKey.extended()
        case .accountExtendedPrivateKey:
            let version = try? HDExtendedKeyVersion(purpose: derivation.purpose, coinType: selectedBlockchain.extendedKeyCoinType, isPrivate: true)
            return try? keychain.derivedKey(path: "m/\(derivation.purpose.rawValue)'/\(selectedBlockchain.coinType)'/\(selectedAccount)'").extended(customVersion: version)
        case .accountExtendedPublicKey:
            let version = try? HDExtendedKeyVersion(purpose: derivation.purpose, coinType: selectedBlockchain.extendedKeyCoinType, isPrivate: false)
            return try? keychain.derivedKey(path: "m/\(derivation.purpose.rawValue)'/\(selectedBlockchain.coinType)'/\(selectedAccount)'").publicKey().extended(customVersion: version)
        }
    }

    private func rootKey(seed: Data?) -> HDPrivateKey? {
        guard let seed, let version = try? HDExtendedKeyVersion(purpose: derivation.purpose, coinType: selectedBlockchain.extendedKeyCoinType) else {
            return nil
        }

        return HDPrivateKey(seed: seed, xPrivKey: version.rawValue)
    }
}

public extension BitcoinExtendedKeyService {
    var derivationSwitchable: Bool {
        switch accountType {
        case .mnemonic: return true
        default: return false
        }
    }

    /// nil when the key does not depend on it.
    var blockchain: BitcoinExtendedKeyBlockchain? {
        derivedFromRoot ? selectedBlockchain : nil
    }

    var blockchainSwitchable: Bool {
        supportedBlockchains.count > 1
    }

    /// The blockchains the current derivation supports; never empty.
    var supportedBlockchains: [BitcoinExtendedKeyBlockchain] {
        var coinTypesDerivableFromKey = [HDExtendedKeyVersion.ExtendedKeyCoinType]()
        if case let .hdExtendedKey(key) = accountType {
            coinTypesDerivableFromKey.append(contentsOf: key.coinTypes)
        }

        switch derivation {
        case .bip44:
            if coinTypesDerivableFromKey.count == 1, coinTypesDerivableFromKey[0] == .litecoin {
                return [.litecoin]
            } else {
                return [.bitcoin, .bitcoinCash, .litecoin, .dash]
            }
        default:
            if coinTypesDerivableFromKey.count == 1, coinTypesDerivableFromKey[0] == .litecoin {
                return [.litecoin]
            } else {
                return [.bitcoin, .litecoin]
            }
        }
    }

    /// The account index; nil when the key does not depend on it.
    var account: Int? {
        derivedFromRoot ? selectedAccount : nil
    }

    /// The key for the current choices, derived on each read; nil when the account has none for `mode`.
    var key: String? {
        switch accountType {
        case .mnemonic:
            guard let rootKey = rootKey(seed: accountType.mnemonicSeed) else {
                return nil
            }

            return key(rootKey: rootKey)
        case let .hdExtendedKey(extendedKey):
            switch extendedKey {
            case let .private(privateKey):
                switch extendedKey.derivedType {
                case .master:
                    return key(rootKey: privateKey)
                case .account:
                    switch mode {
                    case .accountExtendedPrivateKey: return privateKey.extended()
                    case .accountExtendedPublicKey: return privateKey.publicKey().extended()
                    default: return nil
                    }
                default: return nil
                }
            case let .public(publicKey):
                switch extendedKey.derivedType {
                case .account:
                    switch mode {
                    case .accountExtendedPublicKey: return publicKey.extended()
                    default: return nil
                    }
                default: return nil
                }
            }
        default:
            return nil
        }
    }

    var keyIsPrivate: Bool {
        switch mode {
        case .bip32RootKey, .accountExtendedPrivateKey: return true
        case .accountExtendedPublicKey: return false
        }
    }

    /// Falls back to the first supported blockchain when the current one does not support the derivation.
    func set(derivation: MnemonicDerivation) {
        self.derivation = derivation
        syncDerivation()
    }

    func set(blockchain: BitcoinExtendedKeyBlockchain) {
        selectedBlockchain = blockchain
        syncBlockchain()
    }

    func set(account: Int) {
        selectedAccount = account
    }
}
