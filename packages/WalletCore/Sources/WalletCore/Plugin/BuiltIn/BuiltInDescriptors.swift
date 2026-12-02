import Foundation
import MarketKit
import XrpKit

/// The descriptors of the chains still inside `WalletCore`, one list per family. `families` is in the order
/// of `BlockchainType.supported` before any chain moved out, so registering them in this order keeps it.
enum BuiltInDescriptors {
    static let families: [(id: String, descriptors: [BlockchainDescriptor])] = [
        (id: "bitcoin", descriptors: bitcoin),
        (id: "zcash", descriptors: zcash),
        (id: "monero", descriptors: monero),
        (id: "zano", descriptors: zano),
        (id: BlockchainDescriptor.evmFamily, descriptors: evm),
        (id: "tron", descriptors: tron),
        (id: "thorchain", descriptors: thorchain),
        (id: "ton", descriptors: ton),
        (id: "stellar", descriptors: stellar),
        (id: "xrp", descriptors: xrp),
        (id: "solana", descriptors: solana),
    ]

    static let byType: [BlockchainType: BlockchainDescriptor] = Dictionary(
        families.flatMap { $0.descriptors.map { ($0.type, $0) } },
        uniquingKeysWith: { first, _ in first }
    )

    static let supportedTypes: [BlockchainType] = families.flatMap { $0.descriptors.map(\.type) }

    /// The derivations and address types a mnemonic restores; the default is the one a new wallet gets.
    private static func derivedQueries(_ type: BlockchainType) -> (native: [TokenQuery], defaultQuery: TokenQuery) {
        (
            TokenType.Derivation.allCases.map { TokenQuery(blockchainType: type, tokenType: .derived(derivation: $0)) },
            TokenQuery(blockchainType: type, tokenType: .derived(derivation: MnemonicDerivation.default.derivation))
        )
    }

    /// A memo becomes an OP_RETURN output, broadcast in the clear (BitcoinCore OutputSetter): 80 bytes of data
    /// on Bitcoin, Litecoin and Dash, 220 on Bitcoin Cash and eCash.
    static let bitcoin: [BlockchainDescriptor] = {
        let family = "bitcoin"
        let bitcoinQueries = derivedQueries(.bitcoin)
        let litecoinQueries = derivedQueries(.litecoin)

        return [
            BlockchainDescriptor(
                type: .bitcoin,
                family: family,
                order: 0,
                nativeTokenQueries: bitcoinQueries.native,
                defaultTokenQuery: bitcoinQueries.defaultQuery,
                memo: MemoPolicy(type: .onChainPublic, maxBytes: 80, ridesOpReturn: true),
                uriScheme: "bitcoin",
                feePriceScale: .satoshi,
                blockTime: 600,
                description: "BTC (BIP44, BIP49, BIP84, BIP86)",
                removesUriScheme: true,
                flags: [.appStatusVisible]
            ),
            // BCH and eCash keep the scheme prefix as part of the canonical address form
            BlockchainDescriptor(
                type: .bitcoinCash,
                family: family,
                order: 19,
                nativeTokenQueries: TokenType.AddressType.allCases.map {
                    TokenQuery(blockchainType: .bitcoinCash, tokenType: .addressType(type: $0))
                },
                defaultTokenQuery: TokenQuery(blockchainType: .bitcoinCash, tokenType: .addressType(type: BitcoinCashCoinType.default.addressType)),
                memo: MemoPolicy(type: .onChainPublic, maxBytes: 220, ridesOpReturn: true),
                uriScheme: "bitcoincash",
                feePriceScale: .satoshi,
                blockTime: 600,
                description: "BCH (Legacy, CashAddress)",
                removesUriScheme: false,
                flags: [.appStatusVisible]
            ),
            BlockchainDescriptor(
                type: .ecash,
                family: family,
                order: 22,
                memo: MemoPolicy(type: .onChainPublic, maxBytes: 220, ridesOpReturn: true),
                uriScheme: "ecash",
                feePriceScale: .satoshi,
                blockTime: 600,
                description: "XEC",
                removesUriScheme: false,
                flags: [.appStatusVisible]
            ),
            BlockchainDescriptor(
                type: .litecoin,
                family: family,
                order: 18,
                nativeTokenQueries: litecoinQueries.native,
                defaultTokenQuery: litecoinQueries.defaultQuery,
                memo: MemoPolicy(type: .onChainPublic, maxBytes: 80, ridesOpReturn: true),
                uriScheme: "litecoin",
                feePriceScale: .satoshi,
                blockTime: 150,
                description: "LTC (BIP44, BIP49, BIP84, BIP86)",
                removesUriScheme: true,
                flags: [.appStatusVisible]
            ),
            BlockchainDescriptor(
                type: .dash,
                family: family,
                order: 17,
                memo: MemoPolicy(type: .onChainPublic, maxBytes: 80, ridesOpReturn: true),
                uriScheme: "dash",
                feePriceScale: .satoshi,
                blockTime: 150,
                description: "DASH",
                removesUriScheme: true,
                flags: [.appStatusVisible]
            ),
        ]
    }()

    static let zcash: [BlockchainDescriptor] = [
        BlockchainDescriptor(
            type: .zcash,
            family: "zcash",
            order: 3,
            restoreSettingTypes: [.birthdayHeight],
            // shielded memos are encrypted to the recipient; transparent addresses carry no memo at all
            memo: MemoPolicy(type: .onChainPrivate, maxBytes: 512, ridesOpReturn: false),
            uriScheme: "zcash",
            blockTime: 75,
            description: "ZEC",
            // the native coin cannot be sent to the wallet's own address; other token types can
            sendToSelfAllowed: false,
            tokenSendToSelfAllowed: true,
            removesUriScheme: true,
            flags: [.transactionContactFilter, .swapPrivateSendExcluded, .appStatusVisible]
        ),
    ]

    static let monero: [BlockchainDescriptor] = [
        BlockchainDescriptor(
            type: .monero,
            family: "monero",
            order: 2,
            restoreSettingTypes: [.birthdayHeight],
            // MoneroKit stores the memo as a local user note on this device's wallet cache; nothing is broadcast
            memo: MemoPolicy(type: .local, maxBytes: 120, ridesOpReturn: false),
            uriScheme: "monero",
            blockTime: 120,
            description: "XMR",
            removesUriScheme: true,
            flags: [.swapPrivateSendExcluded, .appStatusVisible]
        ),
    ]

    static let zano: [BlockchainDescriptor] = [
        BlockchainDescriptor(
            type: .zano,
            family: "zano",
            order: 4,
            restoreSettingTypes: [.birthdayHeight],
            // ZanoKit passes the memo as the transfer's comment, encrypted on-chain
            memo: MemoPolicy(type: .onChainPrivate, maxBytes: 120, ridesOpReturn: false),
            uriScheme: "zano",
            blockTime: 60,
            description: "ZANO, confidential assets",
            removesUriScheme: true,
            flags: [.swapPrivateSendExcluded]
        ),
    ]

    /// EvmPreSendHandler ignores the memo entirely. Sequencer-run chains (optimism, arbitrumOne, base, zkSync,
    /// robinhood, arc) are not resendable: replacing a pending transaction by nonce does not apply there.
    static let evm: [BlockchainDescriptor] = {
        let accountFlags: BlockchainDescriptor.Flags = [.singleTransactionSource, .transactionContactFilter, .phishingCheck]

        func descriptor(
            _ type: BlockchainType,
            order: Int,
            feePriceScale: FeePriceScale = .gwei,
            resendable: Bool = true,
            blockTime: TimeInterval,
            description: String,
            hashDitCheck: Bool = false
        ) -> BlockchainDescriptor {
            BlockchainDescriptor(
                type: type,
                family: BlockchainDescriptor.evmFamily,
                order: order,
                uriScheme: "ethereum",
                feePriceScale: feePriceScale,
                resendable: resendable,
                blockTime: blockTime,
                description: description,
                removesUriScheme: true,
                flags: hashDitCheck ? accountFlags.union(.hashDitCheck) : accountFlags
            )
        }

        return [
            descriptor(.ethereum, order: 1, blockTime: 12, description: "ETH, ERC20 tokens", hashDitCheck: true),
            descriptor(.polygon, order: 11, blockTime: 2, description: "MATIC, ERC20 tokens", hashDitCheck: true),
            descriptor(.avalanche, order: 20, feePriceScale: .nAvax, blockTime: 2, description: "AVAX, ERC20 tokens"),
            descriptor(.optimism, order: 13, resendable: false, blockTime: 2, description: "L2 chain"),
            descriptor(.arbitrumOne, order: 12, resendable: false, blockTime: 1, description: "L2 chain"),
            descriptor(.gnosis, order: 26, blockTime: 5, description: "xDAI, ERC20 tokens"),
            descriptor(.fantom, order: 27, blockTime: 2, description: "FTM, ERC20 tokens"),
            descriptor(.base, order: 10, resendable: false, blockTime: 2, description: "L2 chain"),
            descriptor(.zkSync, order: 23, resendable: false, blockTime: 2, description: "L2 chain"),
            descriptor(.robinhood, order: 24, resendable: false, blockTime: 2, description: "L2 chain"),
            descriptor(.arc, order: 25, resendable: false, blockTime: 1, description: "USDC, ERC20 tokens"),
            descriptor(.binanceSmartChain, order: 5, blockTime: 1, description: "BNB, BEP20 tokens", hashDitCheck: true),
        ]
    }()

    static let tron: [BlockchainDescriptor] = [
        BlockchainDescriptor(
            type: .tron,
            family: "tron",
            order: 7,
            uriScheme: "tron",
            blockTime: 3,
            description: "TRX, TRC20 tokens",
            sendToSelfAllowed: false,
            removesUriScheme: true,
            flags: [.singleTransactionSource, .transactionContactFilter, .phishingCheck]
        ),
    ]

    /// A THORChain or Maya memo is plainly readable on-chain
    static let thorchain: [BlockchainDescriptor] = [
        BlockchainDescriptor(
            type: .thorChain,
            family: "thorchain",
            order: 8,
            memo: MemoPolicy(type: .onChainPublic, maxBytes: 250, ridesOpReturn: false),
            description: "RUNE, THORChain assets"
        ),
        BlockchainDescriptor(
            type: .mayaChain,
            family: "thorchain",
            order: 9,
            memo: MemoPolicy(type: .onChainPublic, maxBytes: 250, ridesOpReturn: false),
            description: "CACAO"
        ),
    ]

    static let ton: [BlockchainDescriptor] = [
        BlockchainDescriptor(
            type: .ton,
            family: "ton",
            order: 21,
            // a TON comment, kept within one comment cell
            memo: MemoPolicy(type: .onChainPublic, maxBytes: 120, ridesOpReturn: false),
            uriScheme: "ton",
            blockTime: 5,
            description: "TON",
            removesUriScheme: true,
            flags: [.singleTransactionSource, .transactionContactFilter, .appStatusVisible]
        ),
    ]

    static let stellar: [BlockchainDescriptor] = [
        BlockchainDescriptor(
            type: .stellar,
            family: "stellar",
            order: 14,
            // a Stellar text memo
            memo: MemoPolicy(type: .onChainPublic, maxBytes: 28, ridesOpReturn: false),
            uriScheme: "stellar",
            blockTime: 5,
            description: "Stellar",
            removesUriScheme: true,
            // the private send provider delivers no memo with the payout, which exchanges here mostly need
            flags: [.singleTransactionSource, .transactionContactFilter, .phishingCheck, .privateSendUnsupported],
            // the largest amount the network holds: a trust line with this limit has no cap
            unlimitedTokenValue: StellarAdapter.maxValue
        ),
    ]

    static let xrp: [BlockchainDescriptor] = [
        BlockchainDescriptor(
            type: .xrp,
            family: "xrp",
            order: 15,
            // the send form offers no memo: the recipient-facing field is the Payment's DestinationTag
            memo: .none,
            // no standard exists (XLS-32 `xrpl:` is stagnant); this is the Android scheme
            uriScheme: "xrp",
            blockTime: 4,
            description: "XRP, XRPL tokens",
            // the ledger rejects a payment to the sending account itself (temREDUNDANT)
            sendToSelfAllowed: false,
            removesUriScheme: true,
            // the private send provider delivers no destination tag with the payout
            flags: [.singleTransactionSource, .transactionContactFilter, .phishingCheck, .privateSendUnsupported, .destinationTag],
            // the kit's default TrustSet limit stands for "no cap"
            unlimitedTokenValue: XrpKit.Kit.defaultTrustLimit
        ),
    ]

    static let solana: [BlockchainDescriptor] = [
        BlockchainDescriptor(
            type: .solana,
            family: "solana",
            order: 6,
            uriScheme: "solana",
            description: "SOL, SPL tokens",
            removesUriScheme: true
        ),
    ]
}
