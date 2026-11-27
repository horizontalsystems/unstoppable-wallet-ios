import Foundation
import MarketKit
import StellarKit
import TonKit
import XrpKit

public struct AppValue {
    let kind: Kind
    public let value: Decimal

    init(kind: Kind, value: Decimal) {
        self.kind = kind
        self.value = value
    }

    public init(token: Token, value: Decimal) {
        kind = .token(token: token)
        self.value = value
    }

    public init(tokenName: String, tokenCode: String, tokenDecimals: Int, value: Decimal) {
        kind = .unknownToken(tokenName: tokenName, tokenCode: tokenCode, tokenDecimals: tokenDecimals)
        self.value = value
    }

    init(jetton: Jetton, value: Decimal) {
        kind = .jetton(jetton: jetton)
        self.value = value
    }

    init(asset: Asset, value: Decimal) {
        kind = .stellar(asset: asset)
        self.value = value
    }

    init(nftUid: NftUid, tokenName: String?, tokenSymbol: String?, value: Decimal) {
        kind = .nft(nftUid: nftUid, tokenName: tokenName, tokenSymbol: tokenSymbol)
        self.value = value
    }

    init(value: Decimal) {
        kind = .raw
        self.value = value
    }

    public var token: Token? {
        kind.token
    }

    var coin: Coin? {
        kind.coin
    }

    var name: String {
        switch kind {
        case let .token(token): return token.coin.name
        case let .coin(coin, _): return coin.name
        case let .unknownToken(tokenName, _, _): return tokenName
        case let .jetton(jetton): return jetton.name
        case let .stellar(asset): return asset.code
        case let .nft(nftUid, tokenName, _): return tokenName.map { "\($0) #\(nftUid.tokenId)" } ?? "#\(nftUid.tokenId)"
        case .raw: return ""
        }
    }

    var code: String {
        switch kind {
        case let .token(token): return token.coin.code
        case let .coin(coin, _): return coin.code
        case let .unknownToken(_, tokenCode, _): return tokenCode
        case let .jetton(jetton): return jetton.symbol
        case let .stellar(asset): return asset.code
        case let .nft(_, _, tokenSymbol): return tokenSymbol ?? "NFT"
        case .raw: return ""
        }
    }

    var decimals: Int? {
        switch kind {
        case let .token(token): return token.decimals
        case let .coin(_, decimals): return decimals
        case let .unknownToken(_, _, tokenDecimals): return tokenDecimals
        case let .jetton(jetton): return jetton.decimals
        case .stellar: return 7
        case .nft: return nil
        case .raw: return nil
        }
    }

    var isMaxValue: Bool {
        switch kind {
        case let .token(token):
            switch token.blockchain.type {
            case .stellar: return value == StellarAdapter.maxValue
            // the kit's default TrustSet limit stands for "no cap"
            case .xrp: return value == XrpKit.Kit.defaultTrustLimit
            default: ()
            }
        case .stellar: return value == StellarAdapter.maxValue
        default: ()
        }

        return decimals.map { value.isMaxValue(decimals: $0) } ?? false
    }

    public var zeroValue: Bool {
        value == 0
    }

    var abs: AppValue {
        AppValue(kind: kind, value: value.magnitude)
    }

    var negative: AppValue {
        AppValue(kind: kind, value: Decimal(sign: .minus, exponent: value.exponent, significand: value.significand))
    }

    func formattedWith(rounding: Bool, signType: ValueFormatter.SignType = .never, showCode: Bool = true) -> String? {
        if rounding {
            return formattedShort(signType: signType, showCode: showCode)
        }
        return formattedFull(signType: signType, showCode: showCode)
    }

    public func formattedFull(signType: ValueFormatter.SignType = .never, showCode: Bool = true) -> String? {
        switch kind {
        case let .token(token): return ValueFormatter.instance.formatFull(value: value, decimalCount: token.decimals, symbol: showCode ? code : nil, signType: signType)
        case let .coin(_, decimals): return ValueFormatter.instance.formatFull(value: value, decimalCount: decimals, symbol: showCode ? code : nil, signType: signType)
        case let .unknownToken(_, _, tokenDecimals): return ValueFormatter.instance.formatFull(value: value, decimalCount: tokenDecimals, symbol: showCode ? code : nil, signType: signType)
        case let .jetton(jetton): return ValueFormatter.instance.formatFull(value: value, decimalCount: jetton.decimals, symbol: showCode ? code : nil, signType: signType)
        case .stellar: return ValueFormatter.instance.formatFull(value: value, decimalCount: 7, symbol: showCode ? code : nil, signType: signType)
        case .nft: return "\(value.sign == .plus ? "+" : "")\(value)\(showCode ? " \(code)" : "")"
        case .raw: return nil
        }
    }

    public func formattedShort(signType: ValueFormatter.SignType = .never, showCode: Bool = true) -> String? {
        switch kind {
        case let .token(token): return ValueFormatter.instance.formatShort(value: value, decimalCount: token.decimals, symbol: showCode ? code : nil, signType: signType)
        case let .coin(_, decimals): return ValueFormatter.instance.formatShort(value: value, decimalCount: decimals, symbol: showCode ? code : nil, signType: signType)
        case let .unknownToken(_, _, tokenDecimals): return ValueFormatter.instance.formatShort(value: value, decimalCount: tokenDecimals, symbol: showCode ? code : nil, signType: signType)
        case let .jetton(jetton): return ValueFormatter.instance.formatShort(value: value, decimalCount: jetton.decimals, symbol: showCode ? code : nil, signType: signType)
        case .stellar: return ValueFormatter.instance.formatShort(value: value, decimalCount: 7, symbol: showCode ? code : nil, signType: signType)
        case .nft: return "\(value.sign == .plus ? "+" : "")\(value)\(showCode ? " \(code)" : "")"
        case .raw: return nil
        }
    }
}

extension AppValue {
    enum Kind: Equatable {
        case token(token: Token)
        case coin(coin: Coin, decimals: Int)
        /// A token MarketKit does not know: only what the chain reports for it.
        case unknownToken(tokenName: String, tokenCode: String, tokenDecimals: Int)
        case jetton(jetton: Jetton)
        case stellar(asset: Asset)
        case nft(nftUid: NftUid, tokenName: String?, tokenSymbol: String?)
        case raw

        var token: Token? {
            switch self {
            case let .token(token): return token
            default: return nil
            }
        }

        var coin: Coin? {
            switch self {
            case let .token(token): return token.coin
            case let .coin(coin, _): return coin
            default: return nil
            }
        }

        static func == (lhs: Kind, rhs: Kind) -> Bool {
            switch (lhs, rhs) {
            case let (.token(lhsToken), .token(rhsToken)): return lhsToken == rhsToken
            case let (.coin(lhsCoin, lhsDecimals), .coin(rhsCoin, rhsDecimals)): return lhsCoin == rhsCoin && lhsDecimals == rhsDecimals
            case let (.unknownToken(lhsTokenName, lhsTokenCode, lhsTokenDecimals), .unknownToken(rhsTokenName, rhsTokenCode, rhsTokenDecimals)): return lhsTokenName == rhsTokenName && lhsTokenCode == rhsTokenCode && lhsTokenDecimals == rhsTokenDecimals
            case let (.jetton(lhsJetton), .jetton(rhsJetton)): return lhsJetton == rhsJetton
            case let (.stellar(lhsAsset), .stellar(rhsAsset)): return lhsAsset == rhsAsset
            case let (.nft(lhsNftUid, _, _), .nft(rhsNftUid, _, _)): return lhsNftUid == rhsNftUid
            case (.raw, .raw): return true
            default: return false
            }
        }
    }
}

extension AppValue: Equatable {}

public protocol TransferEventsProvider {
    var transferEvents: TransferEvents { get }
}

public struct TransferEvents {
    let incoming: [TransferEvent]
    let outgoing: [TransferEvent]

    public init(incoming: [TransferEvent] = [], outgoing: [TransferEvent] = []) {
        self.incoming = incoming
        self.outgoing = outgoing
    }

    var isEmpty: Bool {
        incoming.isEmpty && outgoing.isEmpty
    }
}

public struct TransferEvent {
    public let address: String
    public let value: AppValue

    public init(address: String, value: AppValue) {
        self.address = address
        self.value = value
    }
}
