import MarketKit
import stellarsdk
import WalletCore

extension StellarPlugin: AccountCapability {
    public func supports(accountType: AccountType, token: Token) -> Bool? {
        guard token.blockchainType == .stellar else {
            return nil
        }

        switch accountType {
        case .mnemonic, .stellarSecretKey, .stellarAccount:
            switch token.type {
            case .native, .stellar: return true
            default: return false
            }
        default:
            return false
        }
    }

    public var watchAddressSupports: [WatchAddressSupport] {
        [WatchAddressSupport(blockchainType: .stellar, priority: 800)]
    }

    public func watchAccountType(address: Address) throws -> AccountType? {
        guard address.blockchainType == .stellar else {
            return nil
        }

        return .stellarAccount(accountId: address.raw)
    }

    public func accountType(privateKey: String) -> AccountType? {
        guard (try? KeyPair(secretSeed: privateKey)) != nil else {
            return nil
        }

        return .stellarSecretKey(secretSeed: privateKey)
    }
}

extension StellarPlugin: AddressCapability {
    public func addressParserItems(blockchainType: BlockchainType, withEns _: Bool) -> [IAddressParserItem] {
        guard blockchainType == .stellar else {
            return []
        }

        return [StellarAddressParserItem()]
    }
}
