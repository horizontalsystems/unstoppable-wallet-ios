import Foundation
import MarketKit
import ThorChainKit
import WalletCore

extension ThorChainPlugin: SwapCapability {
    public func uSwapFinalQuoteBuilders(adapterManager: AdapterManager) -> [USwapFinalQuoteBuilder] {
        [USwapThorChainFinalQuoteBuilder(adapterManager: adapterManager)]
    }

    /// The account's address on the network: derived from the seed, or the watched address of that network.
    public func swapDestinationAddress(blockchainType: BlockchainType, account: Account) throws -> String? {
        switch blockchainType {
        case .thorChain: return try ThorChainAddressResolver.address(account: account, network: .mainnet).raw
        case .mayaChain: return try ThorChainAddressResolver.address(account: account, network: .mayaMainnet).raw
        default: return nil
        }
    }

    public func uSwapTokenQueries(blockchainType: BlockchainType, identifier: String, address _: String?, ticker _: String?) -> [TokenQuery]? {
        switch blockchainType {
        case .thorChain:
            // THORChain-chain entries carry no address: the identifier IS the asset notation
            // (THOR.RUNE, THOR.TCY, THOR.RUJI, or a secured asset such as BTC-BTC / ETH-USDC-0X…).
            // The bank denom follows ThorChainKit's rules: "rune" is the native coin, everything
            // else is a thorChainAsset token ("tcy", "x/ruji", "btc-btc", "eth-usdc-0xa0b8…").
            guard let asset = try? ThorChainKit.Asset(notation: identifier) else {
                return []
            }

            let denom = ThorChainKit.Denom.denom(for: asset)
            return [TokenQuery(blockchainType: .thorChain, tokenType: denom == "rune" ? .native : .thorChainAsset(denom: denom))]

        case .mayaChain:
            // Only the settlement coin is served (MAYA.CACAO); Maya lists no secured assets.
            guard let asset = try? ThorChainKit.Asset(notation: identifier), asset == .cacao else {
                return []
            }

            return blockchainType.nativeTokenQueries

        default:
            return nil
        }
    }
}
