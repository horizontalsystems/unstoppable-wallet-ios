import Foundation
import MarketKit

/// The descriptors of the families inside `WalletCore` without a plugin of their own yet, and the table of every built-in
/// chain. `families` is in the order of `BlockchainType.supported` before any chain moved out, so registering them in
/// this order keeps it.
enum BuiltInDescriptors {
    static let families: [(id: String, descriptors: [BlockchainDescriptor])] = [
        (id: BlockchainDescriptor.evmFamily, descriptors: evm),
        (id: "tron", descriptors: tron),
    ]

    /// Every built-in chain, those of `BitcoinPlugin` included, for the reads before `Core.instance` is set.
    private static let all: [BlockchainDescriptor] = BuiltInPlugins.all().flatMap(\.descriptors)

    static let byType: [BlockchainType: BlockchainDescriptor] = Dictionary(all.map { ($0.type, $0) }, uniquingKeysWith: { first, _ in first })

    static let supportedTypes: [BlockchainType] = all.map(\.type)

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
            description: String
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
                flags: accountFlags
            )
        }

        return [
            descriptor(.ethereum, order: 1, blockTime: 12, description: "ETH, ERC20 tokens"),
            descriptor(.polygon, order: 11, blockTime: 2, description: "MATIC, ERC20 tokens"),
            descriptor(.avalanche, order: 20, feePriceScale: .nAvax, blockTime: 2, description: "AVAX, ERC20 tokens"),
            descriptor(.optimism, order: 13, resendable: false, blockTime: 2, description: "L2 chain"),
            descriptor(.arbitrumOne, order: 12, resendable: false, blockTime: 1, description: "L2 chain"),
            descriptor(.gnosis, order: 26, blockTime: 5, description: "xDAI, ERC20 tokens"),
            descriptor(.fantom, order: 27, blockTime: 2, description: "FTM, ERC20 tokens"),
            descriptor(.base, order: 10, resendable: false, blockTime: 2, description: "L2 chain"),
            descriptor(.zkSync, order: 23, resendable: false, blockTime: 2, description: "L2 chain"),
            descriptor(.robinhood, order: 24, resendable: false, blockTime: 2, description: "L2 chain"),
            descriptor(.arc, order: 25, resendable: false, blockTime: 1, description: "USDC, ERC20 tokens"),
            descriptor(.binanceSmartChain, order: 5, blockTime: 1, description: "BNB, BEP20 tokens"),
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
}
