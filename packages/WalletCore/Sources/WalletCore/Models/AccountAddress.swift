import EvmKit
import Foundation
import MarketKit
import TronKit

public enum AccountAddress {
    private static let builtInProvider = AccountAddressProvider()
    /// The registered providers, the latest first. They precede the built-in one.
    private static var providers = [IAccountAddressProvider]()

    public static func register(_ provider: IAccountAddressProvider) {
        providers.insert(provider, at: 0)
    }

    /// A kit that signs passes the `publicKey` it signs with: its address then comes from that key and nothing is derived.
    static func evmAddress(account: Account, blockchainType: BlockchainType, publicKey: Data? = nil) throws -> EvmKit.Address {
        for provider in providers {
            if let address = try provider.evmAddress(account: account, blockchainType: blockchainType) {
                return address
            }
        }

        if let publicKey {
            return try EvmKit.Signer.address(publicKey: publicKey)
        }

        if let address = try builtInProvider.evmAddress(account: account, blockchainType: blockchainType) {
            return address
        }

        throw AdapterError.unsupportedAccount
    }

    /// `publicKey` as in `evmAddress(account:blockchainType:publicKey:)`.
    static func tronAddress(account: Account, publicKey: Data? = nil) throws -> TronKit.Address {
        for provider in providers {
            if let address = try provider.tronAddress(account: account) {
                return address
            }
        }

        if let publicKey {
            return try TronKit.Signer.address(publicKey: publicKey)
        }

        if let address = try builtInProvider.tronAddress(account: account) {
            return address
        }

        throw AdapterError.unsupportedAccount
    }
}

public protocol IAccountAddressProvider {
    func evmAddress(account: Account, blockchainType: BlockchainType) throws -> EvmKit.Address?
    func tronAddress(account: Account) throws -> TronKit.Address?
}
