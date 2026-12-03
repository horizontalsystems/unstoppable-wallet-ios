import MarketKit
import WalletCore

extension TonPlugin: AccountCapability {
    public func supports(accountType: AccountType, token: Token) -> Bool? {
        guard token.blockchainType == .ton else {
            return nil
        }

        switch accountType {
        case .mnemonic, .tonAddress:
            switch token.type {
            case .native, .jetton: return true
            default: return false
            }
        default:
            return false
        }
    }

    public var watchAddressSupports: [WatchAddressSupport] {
        [WatchAddressSupport(blockchainType: .ton, priority: 400)]
    }

    public func watchAccountType(address: Address) throws -> AccountType? {
        guard address.blockchainType == .ton else {
            return nil
        }

        return .tonAddress(address: address.raw)
    }
}

extension TonPlugin: AddressCapability {
    public func addressParserItems(blockchainType: BlockchainType, withEns _: Bool) -> [IAddressParserItem] {
        guard blockchainType == .ton else {
            return []
        }

        return [TonAddressParserItem()]
    }

    /// The app's own `transfer` link names a TON payment.
    public var uriParsers: [UriParser] {
        [TonTransferDeeplinkParser()]
    }
}

extension TonPlugin: TokenCapability {
    public func addTokenService(blockchain: Blockchain) -> IAddTokenBlockchainService? {
        guard blockchain.type == .ton else {
            return nil
        }

        return AddJettonBlockchainService(blockchain: blockchain)
    }
}
