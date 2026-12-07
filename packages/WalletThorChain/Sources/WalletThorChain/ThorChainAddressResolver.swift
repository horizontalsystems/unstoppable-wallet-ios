import ThorChainKit
import WalletCore

/// Derives the account's address on a thornode-family network: from the seed of a mnemonic account (same coin type,
/// the network's own hrp), or the watched address of a THORChain (mainnet) or Maya (other networks) watch account.
enum ThorChainAddressResolver {
    static func address(account: Account, network: ThorChainKit.Network) throws -> ThorChainKit.Address {
        guard network != .mainnet else {
            return try mainnetAddress(account: account)
        }

        if case let .mayaChainAddress(address) = account.type {
            return try ThorChainKit.Address(address, network: network)
        }

        guard let seed = account.type.mnemonicSeed else {
            throw AdapterError.unsupportedAccount
        }

        return try ThorChainKit.Signer.address(seed: seed, network: network)
    }

    private static func mainnetAddress(account: Account) throws -> ThorChainKit.Address {
        switch account.type {
        case .mnemonic:
            guard let seed = account.type.mnemonicSeed else {
                throw AdapterError.unsupportedAccount
            }
            return try ThorChainKit.Signer.address(seed: seed)

        case let .thorChainAddress(address):
            return try ThorChainKit.Address(address, network: .mainnet)

        default:
            throw AdapterError.unsupportedAccount
        }
    }
}
