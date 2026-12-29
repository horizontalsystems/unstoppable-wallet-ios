import EvmKit
import Foundation
import MarketKit
import TronKit

class AccountAddressProvider: IAccountAddressProvider {
    func evmAddress(account: Account, blockchainType: BlockchainType) throws -> EvmKit.Address? {
        if case let .evmAddress(address) = account.type {
            return address
        }

        let coinType = try Core.shared.evmBlockchainManager.chain(blockchainType: blockchainType).coinType

        guard let key = CoreKeyRefs.evm(accountType: account.type, coinType: coinType) else {
            return nil
        }

        return try EvmKit.Signer.address(publicKey: publicKey(account: account, key: key))
    }

    func tronAddress(account: Account) throws -> TronKit.Address? {
        if case let .tronAddress(address) = account.type {
            return address
        }

        guard let key = CoreKeyRefs.tron(accountType: account.type) else {
            return nil
        }

        return try TronKit.Signer.address(publicKey: publicKey(account: account, key: key))
    }

    /// The stored public key. Until the backfill has stored it, or when the stored value is not a valid key, it is derived from the secret `AccountType` still carries.
    private func publicKey(account: Account, key: KeyRef) throws -> Data {
        if let publicKey = Core.shared.accountPublicKeyManager.publicKey(account: account, key: key), key.isValid(publicKey: publicKey) {
            return publicKey
        }

        guard let secret = AccountSecret(accountType: account.type) else {
            throw AdapterError.unsupportedAccount
        }

        return try SoftwareKeyDeriver(secret: secret).publicKey(PublicKeyRequest(key: key, kind: .publicKey))
    }
}
