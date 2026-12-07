import EvmKit
import MarketKit
import UIKit

extension BlockchainType {
    /// The registered blockchains in registry order; the built-in ones before `Core.instance` is set.
    static var supported: [BlockchainType] {
        Core.instance?.registry.supportedTypes ?? BuiltInDescriptors.supportedTypes
    }

    var imageUrl: String {
        let scale = Int(UIScreen.main.scale)
        return "https://cdn.blocksdecoded.com/blockchain-icons/32px/\(uid)@\(scale)x.png"
    }

    var restoreSettingTypes: [RestoreSettingType] {
        descriptor?.restoreSettingTypes ?? []
    }

    var order: Int {
        descriptor?.order ?? Int.max
    }

    var resendable: Bool {
        descriptor?.resendable ?? true
    }

    var rollupFeeContractAddress: EvmKit.Address? {
        switch self {
        case .optimism, .base:
            return try? EvmKit.Address(hex: "0x420000000000000000000000000000000000000F")
        default: return nil
        }
    }

    /// used for EVM blockchains only
    var feePriceScale: FeePriceScale {
        descriptor?.feePriceScale ?? .gwei
    }

    // TODO: remove this method
    func supports(accountType: AccountType) -> Bool {
        switch accountType {
        case .mnemonic:
            return true
        case .passkeyOwned:
            switch self {
            case .ethereum, .binanceSmartChain:
                return true
            default:
                return false
            }
        case let .hdExtendedKey(key):
            switch self {
            case .bitcoin: return key.coinTypes.contains(where: { $0 == .bitcoin })
            case .litecoin: return key.coinTypes.contains(where: { $0 == .litecoin })
            case .bitcoinCash, .ecash, .dash:
                return key.coinTypes.contains(where: { $0 == .bitcoin })
                    && key.purposes.contains(where: { $0 == .bip44 })
            default: return false
            }
        case .evmPrivateKey, .evmAddress:
            switch self {
            case .ethereum, .binanceSmartChain, .polygon, .avalanche, .optimism, .arbitrumOne,
                 .gnosis, .fantom, .base, .zkSync, .robinhood, .arc:
                return true
            default: return false
            }
        case .trcPrivateKey:
            switch self {
            case .tron: return true
            default: return false
            }
        case .stellarSecretKey, .stellarAccount:
            return self == .stellar
        case .tronAddress:
            return self == .tron
        case .tonAddress:
            return self == .ton
        case .solanaAddress:
            return self == .solana
        case .xrpAddress:
            return self == .xrp
        case .nearAddress:
            return self == .near
        case .thorChainAddress:
            return self == .thorChain
        case .mayaChainAddress:
            return self == .mayaChain
        case let .btcAddress(_, blockchainType, _):
            return self == blockchainType
        case .moneroWatchAccount:
            return self == .monero
        case .zcashViewingKey:
            return self == .zcash
        case .moneroMnemonic:
            return self == .monero
        }
    }

    /// A contract that exposes the native coin through an ERC-20 interface over the same balance.
    /// zkSync reports plain ETH movements as transfers of its L2 ETH system contract; Arc predeploys
    /// a 6-decimal view of its 18-decimal native USDC. Neither is a separate token, so neither may
    /// ever become a wallet of its own. Reading such a transfer as the native coin in history is a
    /// separate decision and is made for Arc only, in `EvmTransactionConverter`.
    var nativeTokenContract: (address: String, decimals: Int)? {
        switch self {
        case .zkSync: return ("0x000000000000000000000000000000000000800a", 18)
        case .arc: return ("0x3600000000000000000000000000000000000000", 6)
        default: return nil
        }
    }

    /// Arc mirrors every native movement as a Transfer log from this address. It is not a contract:
    /// the amount is already carried by the transaction value or an internal transaction, so the log
    /// is dropped from history and never treated as a token.
    static let arcNativeTransferLogAddress = "0xfffffffffffffffffffffffffffffffffffffffe"

    /// Addresses whose Transfer logs must never be offered, or accepted, as an ERC-20 wallet.
    var blockedEip20Addresses: Set<String> {
        switch self {
        case .arc: return Set([nativeTokenContract.map(\.address), Self.arcNativeTransferLogAddress].compactMap { $0?.lowercased() })
        default: return Set(nativeTokenContract.map { [$0.address.lowercased()] } ?? [])
        }
    }

    func isBlockedEip20(address: String) -> Bool {
        blockedEip20Addresses.contains(address.lowercased())
    }

    public var isEvm: Bool {
        descriptor?.family == BlockchainDescriptor.evmFamily
    }

    var isUnsupported: Bool {
        if case .unsupported = self {
            return true
        }
        return false
    }

    var description: String {
        descriptor?.description ?? ""
    }

    var defaultTokenQuery: TokenQuery {
        descriptor?.defaultTokenQuery ?? TokenQuery(blockchainType: self, tokenType: .native)
    }

    public var nativeTokenQueries: [TokenQuery] {
        descriptor?.nativeTokenQueries ?? [TokenQuery(blockchainType: self, tokenType: .native)]
    }

    func supports(restoreMode: BtcRestoreMode) -> Bool {
        guard case .blockchair = restoreMode else {
            return true
        }

        switch self {
        case .bitcoin, .bitcoinCash, .litecoin: return true
        default: return false
        }
    }

    public var blockTime: TimeInterval? {
        descriptor?.blockTime
    }
}

extension Array where Array.Element == BlockchainType {
    func ordered() -> [BlockchainType] {
        sorted { lhs, rhs in
            lhs.order < rhs.order
        }
    }
}
