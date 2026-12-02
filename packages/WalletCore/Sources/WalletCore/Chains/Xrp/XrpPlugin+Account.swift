import MarketKit
import XrpKit

extension XrpPlugin: AccountCapability {
    func supports(accountType: AccountType, token: Token) -> Bool? {
        guard token.blockchainType == .xrp else {
            return nil
        }

        switch accountType {
        case .mnemonic, .xrpAddress:
            switch token.type {
            case .native, .xrpAsset: return true
            default: return false
            }
        default:
            return false
        }
    }

    var watchAddressSupports: [WatchAddressSupport] {
        [WatchAddressSupport(blockchainType: .xrp, priority: 900)]
    }

    func watchAccountType(address: Address) throws -> AccountType? {
        guard address.blockchainType == .xrp else {
            return nil
        }

        // an X-address watches the account behind it; the tag is a payment detail, not an identity
        return .xrpAddress(address: XrpKit.Kit.decode(xAddress: address.raw)?.classicAddress ?? address.raw)
    }
}

extension XrpPlugin: TokenCapability {
    func addTokenService(blockchain: Blockchain) -> IAddTokenBlockchainService? {
        guard blockchain.type == .xrp else {
            return nil
        }

        return AddXrpTokenBlockchainService(blockchain: blockchain)
    }
}

extension XrpPlugin: AddressCapability {
    func addressParserItems(blockchainType: BlockchainType, withEns _: Bool) -> [IAddressParserItem] {
        guard blockchainType == .xrp else {
            return []
        }

        return [XrpAddressParserItem()]
    }
}
