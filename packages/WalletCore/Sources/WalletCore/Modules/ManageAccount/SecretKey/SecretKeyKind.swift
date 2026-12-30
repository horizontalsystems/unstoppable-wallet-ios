import EvmKit
import HsExtensions
import TronKit

enum SecretKeyKind {
    case evmPrivateKey
    case tronPrivateKey

    var title: String {
        switch self {
        case .evmPrivateKey: return "evm_private_key.title".localized
        case .tronPrivateKey: return "tron_private_key.title".localized
        }
    }

    var hint: String {
        switch self {
        case .evmPrivateKey: return "evm_private_key.tap_to_show".localized
        case .tronPrivateKey: return "tron_private_key.tap_to_show".localized
        }
    }

    var statPage: StatPage {
        switch self {
        case .evmPrivateKey: return .evmPrivateKey
        case .tronPrivateKey: return .tronPrivateKey
        }
    }

    var statEntity: StatEntity {
        switch self {
        case .evmPrivateKey: return .evmPrivateKey
        case .tronPrivateKey: return .tronPrivateKey
        }
    }

    /// Reads the key from the exporter: secret key material, meant only for the screen that shows it.
    @MainActor
    func key(account: Account) async throws -> String? {
        // an imported key does not depend on the chain
        let evmChain = self == .evmPrivateKey ? try? Core.shared.evmBlockchainManager.chain(blockchainType: .ethereum) : nil

        return try await Core.shared.secretExporter.withSecret(of: account, reason: .revealToUser) { key(secret: $0, evmChain: evmChain) }
    }

    /// `nil` for a secret that has no such key. `evmChain` gives the coin type of the EVM key of a mnemonic.
    func key(secret: borrowing AccountSecret, evmChain: EvmKit.Chain? = nil) -> String? {
        switch (self, copy secret) {
        case (.evmPrivateKey, .mnemonic):
            guard let seed = secret.mnemonicSeed, let evmChain else {
                return nil
            }
            return try? EvmKit.Signer.privateKey(seed: seed, chain: evmChain).hs.hex
        case let (.evmPrivateKey, .evmPrivateKey(data)):
            return data.hs.hex
        case (.tronPrivateKey, .mnemonic):
            guard let seed = secret.mnemonicSeed else {
                return nil
            }
            return try? TronKit.Signer.privateKey(seed: seed).hs.hex
        case let (.tronPrivateKey, .trcPrivateKey(data)):
            return data.hs.hex
        default:
            return nil
        }
    }
}
