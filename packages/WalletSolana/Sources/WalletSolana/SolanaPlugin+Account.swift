import MarketKit
import WalletCore

extension SolanaPlugin: AccountCapability {
    public func supports(accountType: AccountType, token: Token) -> Bool? {
        guard token.blockchainType == .solana else {
            return nil
        }

        switch accountType {
        case .mnemonic, .solanaAddress:
            switch token.type {
            case .native, .spl: return true
            default: return false
            }
        default:
            return false
        }
    }

    public var watchAddressSupports: [WatchAddressSupport] {
        // bech32 addresses with a checksum go first: the base58-to-32-bytes check alone accepts about one in
        // twelve thor1/maya1 addresses (Android WatchAddressModule keeps Solana last too)
        [WatchAddressSupport(blockchainType: .solana, priority: 700)]
    }

    public func watchAccountType(address: Address) throws -> AccountType? {
        guard address.blockchainType == .solana else {
            return nil
        }

        return .solanaAddress(address: address.raw)
    }
}

extension SolanaPlugin: TokenCapability {
    public func addTokenService(blockchain: Blockchain) -> IAddTokenBlockchainService? {
        guard blockchain.type == .solana else {
            return nil
        }

        return AddSplTokenBlockchainService(blockchain: blockchain, networkManager: networkManager, jupiterApiKey: jupiterApiKey)
    }
}

extension SolanaPlugin: AddressCapability {
    public func addressParserItems(blockchainType: BlockchainType, withEns _: Bool) -> [IAddressParserItem] {
        guard blockchainType == .solana else {
            return []
        }

        return [SolanaAddressParserItem()]
    }
}
