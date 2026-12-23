import MarketKit
import WalletCore
import ZODLSwiftWalletSDK

extension ZcashPlugin: AccountCapability {
    /// A ZEC wallet comes from a BIP39 phrase or a viewing key.
    public func supports(accountType: AccountType, token: Token) -> Bool? {
        guard token.blockchainType == .zcash else {
            return nil
        }

        switch accountType {
        case .mnemonic, .zcashViewingKey: return token.type == .native
        default: return false
        }
    }

    public var watchAddressSupports: [WatchAddressSupport] {
        []
    }

    /// A Zcash address opens no watch account: a viewing key does, through `watchAccountType(viewingKey:)`.
    public func watchAccountType(address _: Address) throws -> AccountType? {
        nil
    }

    public func watchAccountType(viewingKey: String) -> AccountType? {
        ZcashAdapter.normalizedViewingKey(viewingKey, networkType: networkType).map { .zcashViewingKey(ufvk: $0) }
    }

    public func watchAddress(accountType: AccountType) -> String? {
        guard case let .zcashViewingKey(ufvk) = accountType else {
            return nil
        }

        // the adapter's network, not the plugin's: the package's tests call this on an un-bootstrapped plugin
        return ZcashAdapter.watchAddress(ufvk: ufvk)
    }
}

extension ZcashPlugin: AddressCapability {
    public func addressParserItems(blockchainType: BlockchainType, withEns: Bool) -> [IAddressParserItem] {
        addressParserItems(blockchainType: blockchainType, withEns: withEns, filter: nil)
    }

    public func addressParserItems(blockchainType: BlockchainType, withEns: Bool, filter: AddressParserFactory.ParserFilter?) -> [IAddressParserItem] {
        addressParserItems(blockchainType: blockchainType, withEns: withEns, filter: filter, isSwapRecipient: false)
    }

    public func addressParserItems(blockchainType: BlockchainType, withEns: Bool, filter: AddressParserFactory.ParserFilter?, isSwapRecipient: Bool) -> [IAddressParserItem] {
        guard blockchainType == .zcash else {
            return []
        }

        let network = ZcashNetworkBuilder.network(for: networkType)
        // a swap recipient is paid later by someone else, so a Sapling-only one is refused already
        let saplingOnlyRule: ZcashAddressValidator.SaplingOnlyRule = isSwapRecipient
            ? .always
            : .fromNu8(latestHeight: { [weak self] in self?.lastBlockHeight ?? 0 })
        let validator = ZcashAddressValidator(network: network, saplingOnlyRule: saplingOnlyRule)

        let addressType: ZcashAdapter.AddressType? = filter.map {
            switch $0 {
            case .transparentOnly: return .transparent
            case .shieldedOnly: return .shielded
            }
        }
        let zcashParserItem = ZcashAddressParserItem(parserType: .validator(validator), addressType: addressType)

        var handlers: [IAddressParserItem] = [zcashParserItem]
        // name services only where ENS runs (send, contacts), as on Android; the ZNS indexer is mainnet only
        if withEns, networkType == .mainnet {
            let resolver = ZnsResolver(networkManager: networkManager)
            handlers.append(ZnsAddressParserItem(resolver: resolver, rawAddressParserItem: zcashParserItem))
        }

        return handlers
    }
}

extension ZcashPlugin: RestoreSettingsCapability {
    public func birthdayInputProvider(blockchainType: BlockchainType) -> IBirthdayInputProvider? {
        blockchainType == .zcash ? ZCashBirthdayInputProvider() : nil
    }

    /// A new account scans from the latest checkpoint.
    public func createdAccountValue(type: RestoreSettingType, blockchainType: BlockchainType) -> String? {
        guard type == .birthdayHeight, blockchainType == .zcash else {
            return nil
        }

        return "\(ZcashAdapter.newBirthdayHeight(network: ZcashNetworkBuilder.network(for: networkType)))"
    }
}
