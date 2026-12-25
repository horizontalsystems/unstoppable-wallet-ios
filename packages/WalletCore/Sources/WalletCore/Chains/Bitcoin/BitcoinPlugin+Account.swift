import BitcoinCashKit
import BitcoinCore
import BitcoinKit
import DashKit
import ECashKit
import HdWalletKit
import LitecoinKit
import MarketKit

extension BitcoinPlugin: AccountCapability {
    /// The rules of a seed phrase, an extended key and a watched address. nil for every other account type, a passkey
    /// account among them, so the host decides those.
    public func supports(accountType: AccountType, token: Token) -> Bool? {
        guard BtcBlockchainManager.blockchainTypes.contains(token.blockchainType) else {
            return nil
        }

        switch accountType {
        case .mnemonic:
            switch (token.blockchainType, token.type) {
            case (.bitcoin, .derived), (.bitcoinCash, .addressType), (.ecash, .native), (.litecoin, .derived), (.dash, .native): return true
            default: return false
            }
        case let .hdExtendedKey(key):
            return supports(extendedKey: key, token: token)
        case let .btcAddress(_, blockchainType, tokenType):
            return token.blockchainType == blockchainType && token.type == tokenType
        default:
            return nil
        }
    }

    private func supports(extendedKey key: HDExtendedKey, token: Token) -> Bool {
        switch token.blockchainType {
        case .bitcoin, .litecoin:
            guard let derivation = token.type.derivation, key.purposes.contains(where: { $0.mnemonicDerivation == derivation }) else {
                return false
            }

            if token.blockchainType == .bitcoin {
                return key.coinTypes.contains(where: { $0 == .bitcoin })
            }

            return key.coinTypes.contains(where: { $0 == .litecoin })
        default:
            return key.purposes.contains(where: { $0 == .bip44 })
        }
    }

    public var watchAddressSupports: [WatchAddressSupport] {
        BtcBlockchainManager.blockchainTypes.map { WatchAddressSupport(blockchainType: $0, priority: 200, withEns: false) }
    }

    public func watchAccountType(address: Address) throws -> AccountType? {
        guard let address = address as? BitcoinAddress, let blockchainType = address.blockchainType else {
            return nil
        }

        // the Bitcoin Cash and eCash kits watch only P2PKH addresses; a P2SH watch account would have no adapter
        if [.bitcoinCash, .ecash].contains(blockchainType), address.scriptType != .p2pkh {
            throw WatchError.notSupported
        }

        return .btcAddress(address: address.raw, blockchainType: blockchainType, tokenType: address.tokenType)
    }

    /// Without a description of its own, so the watch screen shows its generic "not supported" text.
    enum WatchError: Error {
        case notSupported
    }
}

extension BitcoinPlugin: AddressCapability {
    public func addressParserItems(blockchainType: BlockchainType, withEns: Bool) -> [IAddressParserItem] {
        guard let addressConverter = addressConverter(blockchainType: blockchainType) else {
            return []
        }

        let parserItem = BitcoinAddressParserItem(blockchainType: blockchainType, parserType: .converter(addressConverter))

        var items: [IAddressParserItem] = [parserItem]
        if withEns,
           let rpcSource = Core.shared.evmSyncSourceManager.httpRpcSource(blockchainType: .ethereum),
           let ensParserItem = EnsAddressParserItem(rpcSource: rpcSource, rawAddressParserItem: parserItem)
        {
            items.append(ensParserItem)
        }

        return items
    }

    private func addressConverter(blockchainType: BlockchainType) -> IAddressConverter? {
        let scriptConverter = ScriptConverter()

        let specificAddressConverter: IAddressConverter?
        let network: INetwork
        switch blockchainType {
        case .bitcoin:
            network = BitcoinKit.MainNet()
            specificAddressConverter = SegWitBech32AddressConverter(prefix: network.bech32PrefixPattern, scriptConverter: scriptConverter)
        case .litecoin:
            network = LitecoinKit.MainNet()
            specificAddressConverter = SegWitBech32AddressConverter(prefix: network.bech32PrefixPattern, scriptConverter: scriptConverter)
        case .bitcoinCash:
            network = BitcoinCashKit.MainNet()
            specificAddressConverter = CashBech32AddressConverter(prefix: network.bech32PrefixPattern)
        case .ecash:
            network = ECashKit.MainNet()
            specificAddressConverter = CashBech32AddressConverter(prefix: network.bech32PrefixPattern)
        case .dash:
            network = DashKit.MainNet()
            specificAddressConverter = nil
        default:
            return nil
        }

        let chain = AddressConverterChain()
        chain.prepend(addressConverter: Base58AddressConverter(addressVersion: network.pubKeyHash, addressScriptVersion: network.scriptHash))
        if let specificAddressConverter {
            chain.prepend(addressConverter: specificAddressConverter)
        }

        return chain
    }
}
