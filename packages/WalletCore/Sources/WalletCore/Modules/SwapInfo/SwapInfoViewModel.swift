import Combine
import Foundation
import MarketKit
import RxSwift

class SwapInfoViewModel: ObservableObject {
    private let manager = Core.shared.swapHistoryManager
    private let providerInfoManager = Core.shared.swapProviderInfoManager
    private let reachabilityManager = Core.shared.reachabilityManager
    private let rateService = HistoricalRateService(marketKit: Core.shared.marketKit, currencyManager: Core.shared.currencyManager)

    private var cancellables = Set<AnyCancellable>()
    private let disposeBag = DisposeBag()

    @Published private(set) var swap: Swap
    @Published private(set) var requestRefundLoading = false
    @Published private(set) var rawData: String?
    private var rates = [RateKey: CurrencyValue]()

    @Published var sections = [SendDataSection]()
    @Published var legs = [Leg]()

    init(swap: Swap) {
        self.swap = swap
        rawData = manager.rawData(uid: swap.uid)

        subscribe(&cancellables, manager.swapUpdatePublisher) { [weak self] in self?.handleUpdated(swap: $0) }
        subscribe(MainScheduler.instance, disposeBag, rateService.rateUpdatedObservable) { [weak self] in self?.handle(rate: $0) }

        // The venue name comes from the synced provider list: a screen opened before the first sync
        // shows the humanized id until the list arrives.
        Core.shared.swapProviderManager.$syncVersion
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncSections() }
            .store(in: &cancellables)

        for token in [swap.tokenIn, swap.tokenOut] {
            let rateKey = RateKey(token: token, date: swap.date)
            if let currencyValue = rateService.rate(key: rateKey) {
                rates[rateKey] = currencyValue
            } else {
                rateService.fetchRate(key: rateKey)
            }
        }

        syncSections()
        syncLegs()
    }

    private func handleUpdated(swap: Swap) {
        guard self.swap.uid == swap.uid else {
            return
        }

        DispatchQueue.main.async {
            self.swap = swap
            self.syncRawData()

            self.syncSections()
            self.syncLegs()
        }
    }

    func refreshRawData() -> String? {
        syncRawData()
        return rawData
    }

    /// A failed re-read keeps the last good value; an unchanged value is not republished.
    private func syncRawData() {
        if let fresh = manager.rawData(uid: swap.uid), fresh != rawData {
            rawData = fresh
        }
    }

    private func handle(rate: (RateKey, CurrencyValue)) {
        rates[rate.0] = rate.1
        syncSections()
    }

    private func syncSections() {
        let rateKeyIn = RateKey(token: swap.tokenIn, date: swap.date)
        let rateKeyOut = RateKey(token: swap.tokenOut, date: swap.date)

        var fields: [SendField] = []
        if [.swap, .splitSwap].contains(swap.operation), !swap.status.isExpected {
            fields.append(
                .simpleValue(
                    title: "swap_info.provider".localized,
                    value: Core.shared.swapProviderManager.venue(id: swap.providerId).name
                )
            )
        }

        fields.append(
            .simpleValue(
                title: "swap_info.date".localized,
                value: DateHelper.instance.formatFullTime(from: swap.date)
            )
        )

        if [.swap, .splitSwap].contains(swap.operation) {
            // The estimate captured when the swap was sent; single route, so no baseline. Always in Jacob.
            if let timeState = MultiSwapViewModel.timeState(for: swap.estimatedTime, baseline: nil) {
                fields.append(
                    .simpleValue(
                        title: ComponentInformedTitle("swap.swapped_time".localized, info: .swapTime),
                        value: ComponentText(text: MultiSwapQuotesView.string(time: timeState.value), colorStyle: .warning)
                    )
                )
            }
        } else if swap.isPending, let estimatedTime = swap.estimatedTime {
            fields.append(
                .simpleValue(
                    title: "private_send.estimated_time".localized,
                    value: Duration.seconds(estimatedTime).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow))
                )
            )
        }

        if swap.operation != .privateSend, let recipient = swap.recipient {
            fields.append(
                .recipient(
                    title: "swap_info.recipient".localized,
                    value: recipient,
                    copyable: true,
                    blockchainType: swap.tokenOut.blockchainType
                )
            )
        }

        let amountIn = SendField.amount(
            token: swap.tokenIn,
            appValueType: .regular(appValue: AppValue(token: swap.tokenIn, value: swap.amountIn)),
            currencyValue: rates[rateKeyIn].map { CurrencyValue(currency: $0.currency, value: swap.amountIn * $0.value) }
        )

        let amountOut = SendField.amount(
            token: swap.tokenOut,
            appValueType: .regular(appValue: AppValue(token: swap.tokenOut, value: swap.amountOut)),
            currencyValue: rates[rateKeyOut].map { CurrencyValue(currency: $0.currency, value: swap.amountOut * $0.value) }
        )

        let flowSection: SendDataSection

        // the split layout needs every recipient's amount; until the track reports them it reads as one
        // swap followed by the recipients' addresses, which are known from the start
        if swap.operation == .splitSwap, let outputs = swap.outputs, !outputs.isEmpty {
            if outputs.allSatisfy({ $0.toAmount != nil }) {
                flowSection = splitFlowSection(amountIn: amountIn, outputs: outputs, rate: rates[rateKeyOut])
            } else {
                flowSection = splitRecipientsFlowSection(amountIn: amountIn, amountOut: amountOut, outputs: outputs)
            }
        } else {
            // Private send mirrors its confirmation: what the recipient gets, then the recipient
            let flowFields: [SendField] = switch swap.operation {
            case .privateSend: [amountOut] + (swap.recipient.map { [.address(value: $0, blockchainType: swap.tokenOut.blockchainType)] } ?? [])
            case .swap, .splitSwap, .crossPay: [amountIn, amountOut]
            }

            flowSection = .init(flowFields, isFlow: true)
        }

        let sections: [SendDataSection] = [
            flowSection,
            .init(fields, isMain: false),
        ]

        DispatchQueue.main.async {
            self.sections = sections
        }
    }

    /// Input, then an output + address pair per recipient, as on the split confirmation
    private func splitFlowSection(amountIn: SendField, outputs: [Swap.Output], rate: CurrencyValue?) -> SendDataSection {
        var fields = [amountIn]
        // dividers[i] sits after fields[i], so each one is added together with the field it precedes
        var dividers = [SendDataSection.FlowDivider]()
        let percents = Self.percents(outputs: outputs)

        for (position, output) in outputs.enumerated() {
            let amount = output.toAmount ?? 0

            dividers.append(position == 0 ? .arrow : .line)
            fields.append(
                .splitOutput(
                    token: swap.tokenOut,
                    percent: percents[position],
                    appValueType: .regular(appValue: AppValue(token: swap.tokenOut, value: amount)),
                    currencyValue: rate.map { CurrencyValue(currency: $0.currency, value: amount * $0.value) }
                )
            )

            if let toAddress = output.toAddress {
                dividers.append(.hidden)
                fields.append(
                    .recipient(
                        title: "swap.private.address".localized(output.index + 1),
                        value: toAddress,
                        copyable: true,
                        blockchainType: swap.tokenOut.blockchainType
                    )
                )
            }
        }

        return .init(fields, isFlow: true, flowDividers: dividers)
    }

    /// Input and the total output, then every recipient's address: the split before its payouts are known
    private func splitRecipientsFlowSection(amountIn: SendField, amountOut: SendField, outputs: [Swap.Output]) -> SendDataSection {
        var fields = [amountIn, amountOut]
        // dividers[i] sits after fields[i]
        var dividers: [SendDataSection.FlowDivider] = [.arrow]

        for output in outputs {
            guard let toAddress = output.toAddress else {
                continue
            }

            dividers.append(.line)
            fields.append(
                .recipient(
                    title: "swap.private.address".localized(output.index + 1),
                    value: toAddress,
                    copyable: true,
                    blockchainType: swap.tokenOut.blockchainType
                )
            )
        }

        return .init(fields, isFlow: true, flowDividers: dividers)
    }

    /// Each output's share of the deposit; the last one takes the rounding remainder so they add up to 100
    static func percents(outputs: [Swap.Output]) -> [Int] {
        // One unit for every output: the deposit shares (tokenIn) when all are known, else the payouts (tokenOut)
        let fromAmounts = outputs.compactMap(\.fromAmount)
        let amounts = fromAmounts.count == outputs.count ? fromAmounts : outputs.map { $0.toAmount ?? 0 }
        let total = amounts.reduce(0, +)

        guard total > 0 else {
            return outputs.map { _ in 0 }
        }

        var percents = amounts.dropLast().map { amount in
            NSDecimalNumber(decimal: amount / total * 100).rounding(accordingToBehavior: nil).intValue
        }
        percents.append(100 - percents.reduce(0, +))

        return percents
    }

    private lazy var legsBuilder = SwapLegsBuilder(
        chainExplorerUrl: { [weak self] in self?.explorerUrl(chainId: $0, hash: $1) },
        blockchainExplorerUrl: { [weak self] in self?.explorerUrl(blockchainType: $0, hash: $1) }
    )

    private func syncLegs() {
        legs = legsBuilder.legs(swap: swap)
    }

    private func explorerUrl(chainId: String, hash: String) -> String? {
        switch chainId {
        case "thorchain-1": return "https://thorchain.net/tx/" + hash
        case "near": return "https://nearblocks.io/txns/" + hash
        default: ()
        }

        guard let blockchainType = USwapAssetMapping.blockchainTypeMap[chainId] else {
            return nil
        }

        return explorerUrl(blockchainType: blockchainType, hash: hash)
    }

    private func explorerUrl(blockchainType: BlockchainType, hash: String) -> String? {
        if blockchainType.isEvm {
            return Core.shared.evmSyncSourceManager.syncSource(blockchainType: blockchainType).transactionSource.transactionUrl(hash: hash)
        }

        switch blockchainType {
        case .bitcoin: return "https://blockchair.com/bitcoin/transaction/" + hash
        case .bitcoinCash: return "https://blockchair.com/bitcoin-cash/transaction/" + hash
        case .dash: return "https://blockchair.com/dash/transaction/" + hash
        case .ecash: return "https://blockchair.com/ecash/transaction/" + hash
        case .litecoin: return "https://blockchair.com/litecoin/transaction/" + hash
        case .monero: return "https://blockchair.com/monero/transaction/" + hash
        case .zcash: return "https://blockchair.com/zcash/transaction/" + hash
        case .stellar: return "https://stellar.expert/explorer/public/tx/" + hash
        case .ton: return "https://tonviewer.com/transaction/" + hash
        case .zano: return "https://explorer.zano.org/transaction/" + hash
        case .tron: return "https://tronscan.org/#/transaction/" + hash
        default: return nil
        }
    }

    @MainActor func preloadRefundContacts() async {
        if providerInfoManager.hasCache {
            return
        }

        guard reachabilityManager.isReachable else {
            return
        }

        requestRefundLoading = true

        defer {
            requestRefundLoading = false
        }

        await preloadRefundContacts(timeout: 6)
    }

    private func preloadRefundContacts(timeout: TimeInterval) async {
        providerInfoManager.startPreload()

        let startedAt = Date()
        while !providerInfoManager.hasCache, Date().timeIntervalSince(startedAt) < timeout {
            try? await Task.sleep(seconds: 0.1)
        }
    }
}

extension SwapInfoViewModel {
    typealias Leg = SwapLegsBuilder.Leg
}
