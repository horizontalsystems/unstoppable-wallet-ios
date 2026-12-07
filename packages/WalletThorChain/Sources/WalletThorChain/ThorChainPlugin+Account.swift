import MarketKit
import ThorChainKit
import WalletCore

extension ThorChainPlugin: AccountCapability {
    /// RUNE and THORChain assets come from a BIP39 phrase or a THORChain watch address, CACAO from a BIP39 phrase or a
    /// Maya watch address.
    public func supports(accountType: AccountType, token: Token) -> Bool? {
        switch token.blockchainType {
        case .thorChain:
            switch accountType {
            case .mnemonic, .thorChainAddress:
                switch token.type {
                case .native, .thorChainAsset: return true
                default: return false
                }
            default: return false
            }
        case .mayaChain:
            switch accountType {
            case .mnemonic, .mayaChainAddress: return token.type == .native
            default: return false
            }
        default:
            return nil
        }
    }

    /// bech32 with a checksum goes before Solana (700, its plugin): its base58-to-32-bytes check alone accepts about one
    /// in twelve thor1/maya1 addresses (Android WatchAddressModule keeps Solana last too).
    public var watchAddressSupports: [WatchAddressSupport] {
        [
            WatchAddressSupport(blockchainType: .thorChain, priority: 500),
            WatchAddressSupport(blockchainType: .mayaChain, priority: 600),
        ]
    }

    public func watchAccountType(address: WalletCore.Address) throws -> AccountType? {
        switch address.blockchainType {
        case .thorChain:
            // the parser passes the input through; an all-uppercase QR form must not become a second account
            return try .thorChainAddress(address: ThorChainKit.Address(address.raw, network: .mainnet).raw)
        case .mayaChain:
            return try .mayaChainAddress(address: ThorChainKit.Address(address.raw, network: .mayaMainnet).raw)
        default:
            return nil
        }
    }
}

extension ThorChainPlugin: AddressCapability {
    /// A THORChain or Maya address of the network's own prefix; neither network has a name service.
    public func addressParserItems(blockchainType: BlockchainType, withEns _: Bool) -> [IAddressParserItem] {
        switch blockchainType {
        case .thorChain: return [ThorChainAddressParserItem()]
        case .mayaChain: return [ThorChainAddressParserItem(blockchainType: .mayaChain, network: .mayaMainnet)]
        default: return []
        }
    }
}
