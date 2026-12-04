import Foundation
import MarketKit
import WalletCore
import ZanoKit

extension ZanoPlugin: AccountCapability {
    /// A Zano wallet comes from a BIP39 phrase only; there are no Zano watch accounts.
    public func supports(accountType: AccountType, token: Token) -> Bool? {
        guard token.blockchainType == .zano else {
            return nil
        }

        switch accountType {
        case .mnemonic:
            switch token.type {
            case .native, .zanoAsset: return true
            default: return false
            }
        default:
            return false
        }
    }

    public var watchAddressSupports: [WatchAddressSupport] {
        []
    }

    public func watchAccountType(address _: Address) throws -> AccountType? {
        nil
    }
}

extension ZanoPlugin: AddressCapability {
    /// Aliases are a name service, so they resolve only where ENS runs, as on Android (`ZanoChainPlugin.domainAddressHandlers`).
    public func addressParserItems(blockchainType: BlockchainType, withEns: Bool) -> [IAddressParserItem] {
        guard blockchainType == .zano else {
            return []
        }

        var handlers: [IAddressParserItem] = [ZanoAddressParserItem()]

        if withEns {
            let aliasResolver = ZanoAliasResolver(zanoNodeManager: nodeManager, networkManager: networkManager)
            handlers.append(ZanoAliasAddressParserItem(resolver: aliasResolver))
        }

        return handlers
    }
}

extension ZanoPlugin: TokenCapability {
    public func addTokenService(blockchain: Blockchain) -> IAddTokenBlockchainService? {
        guard blockchain.type == .zano else {
            return nil
        }

        return AddZanoTokenBlockchainService(blockchain: blockchain, networkManager: networkManager, zanoNodeManager: nodeManager)
    }
}

extension ZanoPlugin: RestoreSettingsCapability {
    public func birthdayInputProvider(blockchainType: BlockchainType) -> IBirthdayInputProvider? {
        guard blockchainType == .zano else {
            return nil
        }

        return ZanoBirthdayInputProvider()
    }

    /// A new wallet scans from today's height.
    public func createdAccountValue(type: RestoreSettingType, blockchainType: BlockchainType) -> String? {
        guard blockchainType == .zano, type == .birthdayHeight else {
            return nil
        }

        return "\(ZanoKit.RestoreHeight.getHeight(date: Date()))"
    }
}
