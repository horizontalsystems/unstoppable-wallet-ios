import EvmKit
import MarketKit
import TronKit

class AccountAddressProvider: IAccountAddressProvider {
    func evmAddress(account: Account, blockchainType: BlockchainType) throws -> EvmKit.Address? {
        switch account.type {
        case .mnemonic:
            guard let seed = account.type.mnemonicSeed else {
                throw AdapterError.unsupportedAccount
            }
            let chain = try Core.shared.evmBlockchainManager.chain(blockchainType: blockchainType)
            return try EvmKit.Signer.address(seed: seed, chain: chain)

        case let .evmPrivateKey(data):
            return try EvmKit.Signer.address(privateKey: data)

        case let .evmAddress(address):
            return address

        default:
            return nil
        }
    }

    func tronAddress(account: Account) throws -> TronKit.Address? {
        switch account.type {
        case .mnemonic:
            guard let seed = account.type.mnemonicSeed else {
                throw AdapterError.unsupportedAccount
            }
            return try TronKit.Signer.address(seed: seed)

        case let .trcPrivateKey(data):
            // TronKit does not check the key. Accounts saved earlier may contain an invalid one.
            guard Secp256k1PrivateKey.isValid(data) else {
                throw AddressError.invalidPrivateKey
            }

            return try TronKit.Signer.address(privateKey: data)

        case let .tronAddress(address):
            return address

        default:
            return nil
        }
    }
}

extension AccountAddressProvider {
    enum AddressError: Error {
        case invalidPrivateKey
    }
}
