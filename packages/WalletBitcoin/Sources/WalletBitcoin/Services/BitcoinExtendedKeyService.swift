import BitcoinCashKit
import BitcoinKit
import DashKit
import Foundation
@preconcurrency import HdWalletKit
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

/// Gives the extended key of an account for the chosen derivation, blockchain and account index: a private key from the
/// exporter, a public one from the stored public keys. It holds no secret; what `key()` returns may be a private key, which
/// the host never logs, stores or sends. Meant for the main thread.
public final class BitcoinExtendedKeyService {
    public let mode: BitcoinExtendedKeyMode
    private let walletAccount: WalletCore.Account
    private let extendedPublicKey: (KeyRef) async throws -> HDPublicKey?
    private let secretExporter: any IAccountSecretExporter

    public private(set) var derivation: MnemonicDerivation = .bip44
    private var selectedBlockchain: BitcoinExtendedKeyBlockchain = .bitcoin
    private var selectedAccount: Int = 0

    /// `extendedPublicKey` gives the public key of the account's secret for a reference made by this class.
    init(
        mode: BitcoinExtendedKeyMode, account: WalletCore.Account, secretExporter: any IAccountSecretExporter,
        extendedPublicKey: @escaping (KeyRef) async throws -> HDPublicKey?
    ) {
        self.mode = mode
        walletAccount = account
        self.secretExporter = secretExporter
        self.extendedPublicKey = extendedPublicKey

        syncDerivation()
    }

    /// The type of the account and what its imported key opens; the secret is not read from it.
    private var accountType: AccountType {
        walletAccount.type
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

    private var selection: Selection {
        Selection(
            mode: mode,
            purpose: derivation.purpose,
            coinType: selectedBlockchain.coinType,
            extendedKeyCoinType: selectedBlockchain.extendedKeyCoinType,
            account: UInt32(selectedAccount)
        )
    }

    @MainActor
    private func publicKey() async throws -> String? {
        let selection = selection
        let version = try HDExtendedKeyVersion(purpose: selection.purpose, coinType: selection.extendedKeyCoinType, isPrivate: false)
        let path = CoreKeyRefs.bitcoinAccountPath(purpose: selection.purpose, coinType: selection.coinType, account: selection.account)

        switch accountType {
        case .mnemonic:
            return try await extendedPublicKey(.derived(curve: .secp256k1, path: path))?.extended(customVersion: version)
        case let .hdExtendedKey(extendedKey):
            switch (extendedKey, extendedKey.derivedType) {
            case (.private, .master):
                return try await extendedPublicKey(KeyRef(curve: .secp256k1, source: .extendedKeyChild(path: path)))?.extended(customVersion: version)
            case (.private, .account):
                return try await extendedPublicKey(CoreKeyRefs.secp256k1AccountKey)?.extended()
            case let (.public(publicKey), .account):
                return publicKey.extended()
            default:
                return nil
            }
        default:
            return nil
        }
    }

    private static func privateKey(secret: borrowing AccountSecret, selection: Selection) -> String? {
        switch copy secret {
        case .mnemonic:
            guard let seed = secret.mnemonicSeed, let version = try? HDExtendedKeyVersion(purpose: selection.purpose, coinType: selection.extendedKeyCoinType) else {
                return nil
            }

            return privateKey(rootKey: HDPrivateKey(seed: seed, xPrivKey: version.rawValue), selection: selection)
        case let .hdExtendedKey(extendedKey):
            guard case let .private(privateKey) = extendedKey else {
                return nil
            }

            switch extendedKey.derivedType {
            case .master: return Self.privateKey(rootKey: privateKey, selection: selection)
            case .account: return selection.mode == .accountExtendedPrivateKey ? privateKey.extended() : nil
            case .bip32: return nil
            }
        default:
            return nil
        }
    }

    private static func privateKey(rootKey: HDPrivateKey, selection: Selection) -> String? {
        switch selection.mode {
        case .bip32RootKey:
            return rootKey.extended()
        case .accountExtendedPrivateKey:
            let version = try? HDExtendedKeyVersion(purpose: selection.purpose, coinType: selection.extendedKeyCoinType, isPrivate: true)
            let path = "m/\(selection.purpose.rawValue)'/\(selection.coinType)'/\(selection.account)'"
            return try? HDKeychain(privateKey: rootKey).derivedKey(path: path).extended(customVersion: version)
        case .accountExtendedPublicKey:
            return nil
        }
    }
}

private extension BitcoinExtendedKeyService {
    /// What `key()` was asked for: the choices may change while the secret is read.
    struct Selection: Sendable {
        let mode: BitcoinExtendedKeyMode
        let purpose: Purpose
        let coinType: UInt32
        let extendedKeyCoinType: HDExtendedKeyVersion.ExtendedKeyCoinType
        let account: UInt32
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

    /// The key for the current choices; `nil` when the account has none for `mode`. A private key is one read of the secret
    /// for each call.
    @MainActor
    func key() async throws -> String? {
        guard keyIsPrivate else {
            return try await publicKey()
        }

        let selection = selection
        return try await secretExporter.withSecret(of: walletAccount, reason: .revealToUser) { Self.privateKey(secret: $0, selection: selection) }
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
