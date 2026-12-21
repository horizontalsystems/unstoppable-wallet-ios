import Combine
import EvmKit
import HsToolKit
import MarketKit
import SwiftUI

class EvmTransactionService: TransactionService {
    override class func instance(sendData: SendData, baseToken: Token, initialTransactionSettings: InitialTransactionSettings?) -> ITransactionService? {
        guard EvmBlockchainManager.blockchainTypes.contains(baseToken.blockchainType),
              let evmKitWrapper = try? Core.shared.evmBlockchainManager.evmKitManager(blockchainType: baseToken.blockchainType).evmKitWrapper
        else { return nil }

        let evmKit = evmKitWrapper.evmKit

        if case let .evmResend(blockchainType, transaction, _) = sendData {
            guard blockchainType == baseToken.blockchainType, transaction.from == evmKit.receiveAddress, transaction.nonce != nil else { return nil }
            return EvmTransactionService(blockchainType: blockchainType, evmKit: evmKit, evmKitWrapper: evmKitWrapper, initialTransactionSettings: initialTransactionSettings, previousTransaction: transaction)
        }

        return EvmTransactionService(blockchainType: baseToken.blockchainType, evmKit: evmKit, evmKitWrapper: evmKitWrapper, initialTransactionSettings: initialTransactionSettings)
    }

    private static let tipsSafeRangeBounds = RangeBounds(lower: .factor(0.9), upper: .factor(1.5))
    private static let legacyGasPriceSafeRangeBounds = RangeBounds(lower: .factor(0.9), upper: .factor(1.5))

    static let priorityLegacyGasPricePercent = 120

    private let evmKit: EvmKit.Kit
    /// Not used, only kept: a released wrapper stops its kit, and a stopped kit can't send requests over a WebSocket.
    private let evmKitWrapper: EvmKitWrapper?
    private let blockchainType: BlockchainType
    private let chain: Chain
    private let rpcSource: RpcSource
    private let previousTransaction: EvmKit.Transaction?
    private let networkManager = Core.shared.networkManager
//    private let networkManager = NetworkManager(logger: Logger(minLogLevel: .debug))

    private let updateSubject = PassthroughSubject<Void, Never>()

    private var feePriority: FeePriority = .standard
    private var networkGasPrice: GasPrice?
    var recommendedGasPrice: GasPrice? {
        gasPriceData?.recommended
    }

    private var gasPriceData: GasPriceData? {
        networkGasPrice.map { Self.gasPriceData(network: $0, previousTransaction: previousTransaction, custom: gasPrice) }
    }

    private var gasPrice: GasPrice? {
        didSet {
            validateGasPrice()
        }
    }

    private(set) var minimumNonce: Int?
    private(set) var nextNonce: Int?
    private(set) var nonce: Int? {
        didSet {
            validateNonce()
        }
    }

    private var gasPriceWarnings: [GasDataWarning] = []
    private var nonceErrors: [NonceError] = []

    init?(blockchainType: BlockchainType, evmKit: EvmKit.Kit, evmKitWrapper: EvmKitWrapper? = nil, initialTransactionSettings: InitialTransactionSettings?, previousTransaction: EvmKit.Transaction? = nil) {
        guard let chain = try? Core.shared.evmBlockchainManager.chain(blockchainType: blockchainType),
              let rpcSource = Core.shared.evmSyncSourceManager.httpRpcSource(blockchainType: blockchainType)
        else {
            return nil
        }

        self.chain = chain
        self.blockchainType = blockchainType
        self.evmKit = evmKit
        self.evmKitWrapper = evmKitWrapper
        self.rpcSource = rpcSource
        self.previousTransaction = previousTransaction
        nonce = previousTransaction?.nonce

        if case let .evm(gasPrice, nonce) = initialTransactionSettings {
            if let gasPrice {
                self.gasPrice = gasPrice
            }

            if let nonce, previousTransaction == nil {
                self.nonce = nonce
            }
        }
    }

    private func validateGasPrice() {
        gasPriceWarnings = Self.validateGasPrice(recommended: recommendedGasPrice, current: currentGasPrice)
    }

    private func validateNonce() {
        nonceErrors = Self.validateNonce(nonce: nonce, minimumNonce: minimumNonce)
    }
}

extension EvmTransactionService: ITransactionService {
    var transactionSettings: TransactionSettings? {
        guard let gasPriceData else {
            return nil
        }

        return .evm(
            gasPriceData: gasPriceData,
            nonce: nonce
        )
    }

    var modified: Bool {
        gasPrice != nil || (nonceEditable && nonce != nil)
    }

    var cautions: [CautionNew] {
        var cautions = [CautionNew]()

        for warning in gasPriceWarnings {
            cautions.append(warning.caution)
        }

        for error in nonceErrors {
            cautions.append(error.caution)
        }

        return cautions
    }

    var updatePublisher: AnyPublisher<Void, Never> {
        updateSubject.eraseToAnyPublisher()
    }

    func sync() async throws {
        let networkGasPrice: GasPrice

        if isEIP1559Supported {
            networkGasPrice = try await EIP1559GasPriceProvider.gasPrice(networkManager: networkManager, rpcSource: rpcSource, priority: Self.eip1559Priority(feePriority: feePriority))
        } else {
            let gasPrice = try await LegacyGasPriceProvider.gasPrice(networkManager: networkManager, rpcSource: rpcSource)
            networkGasPrice = Self.prioritizedLegacy(gasPrice: gasPrice, feePriority: feePriority)
        }

        var minimumNonce: Int?
        var nextNonce: Int?

        if previousTransaction == nil {
            minimumNonce = try await evmKit.nonce(defaultBlockParameter: .latest)
            nextNonce = try await evmKit.nonce(defaultBlockParameter: .pending)
        }

        // Syncs can overlap (SendViewModel does not wait for a cancelled one) and run off the main
        // actor, while the UI reads this state on it: commit everything in a single main-actor turn.
        try await MainActor.run { [minimumNonce, nextNonce] in
            // A superseded sync must not land its (older) results over a newer one. Checked here, in the
            // same turn as the commit: SendViewModel cancels on the main actor, so nothing can interleave.
            try Task.checkCancellation()

            self.networkGasPrice = networkGasPrice

            if let previousTransaction {
                self.nextNonce = previousTransaction.nonce
                validateGasPrice()
            } else {
                self.minimumNonce = minimumNonce
                self.nextNonce = nextNonce
            }
        }
    }
}

extension EvmTransactionService {
    var isEIP1559Supported: Bool {
        chain.isEIP1559Supported
    }

    var currentGasPrice: GasPrice? {
        gasPrice ?? gasPriceData?.userDefined
    }

    var defaultGasPrice: GasPrice? {
        networkGasPrice.map { Self.gasPriceData(network: $0, previousTransaction: previousTransaction, custom: nil).userDefined }
    }

    var nonceEditable: Bool {
        previousTransaction == nil
    }

    var currentNonce: Int? {
        nonce ?? nextNonce
    }

    func set(gasPrice: GasPrice?) {
        self.gasPrice = gasPrice
        updateSubject.send()
    }

    func set(nonce: Int?) {
        guard nonceEditable else { return }
        self.nonce = nonce
        updateSubject.send()
    }
}

extension EvmTransactionService: IFeePriorityConfigurable {
    /// No update is emitted: the value is set before the first sync.
    func set(feePriority: FeePriority) {
        self.feePriority = feePriority
    }
}

extension EvmTransactionService {
    static func eip1559Priority(feePriority: FeePriority) -> EIP1559GasPriceProvider.Priority {
        switch feePriority {
        case .standard: return .standard
        case .priority: return .high
        }
    }

    static func prioritizedLegacy(gasPrice: GasPrice, feePriority: FeePriority) -> GasPrice {
        guard feePriority == .priority, case let .legacy(legacyGasPrice) = gasPrice else {
            return gasPrice
        }

        // A node-supplied price that would overflow when scaled is used as it is.
        let (scaled, multiplyOverflow) = legacyGasPrice.multipliedReportingOverflow(by: priorityLegacyGasPricePercent)
        let (roundedUp, addOverflow) = scaled.addingReportingOverflow(99)

        guard !multiplyOverflow, !addOverflow else {
            return gasPrice
        }

        return .legacy(gasPrice: roundedUp / 100)
    }

    static func gasPriceData(network: GasPrice, previousTransaction: EvmKit.Transaction?, custom: GasPrice?) -> GasPriceData {
        let recommended: GasPrice
        let defaultPrice: GasPrice

        switch network {
        case let .legacy(gasPrice):
            recommended = .legacy(gasPrice: max(gasPrice, previousTransaction?.gasPrice ?? gasPrice))
            // The recommendation is floored; the default selection is the network price.
            defaultPrice = network
        case let .eip1559(maxFee, tips):
            if let previousMaxFee = previousTransaction?.maxFeePerGas, let previousTips = previousTransaction?.maxPriorityFeePerGas {
                let recommendedTips = max(tips, previousTips)
                recommended = .eip1559(maxFeePerGas: max(maxFee - tips + recommendedTips, previousMaxFee), maxPriorityFeePerGas: recommendedTips)
            } else {
                recommended = network
            }
            defaultPrice = recommended
        }

        return GasPriceData(recommended: recommended, userDefined: custom ?? defaultPrice)
    }

    static func validateGasPrice(recommended: GasPrice?, current: GasPrice?) -> [GasDataWarning] {
        var warnings = [GasDataWarning]()

        switch (recommended, current) {
        case (let .eip1559(recommendedMaxFee, recommendedTips), let .eip1559(maxFee, tips)):
            let recommendedBaseFee = (recommendedMaxFee - recommendedTips) * 100 / GasPrice.eip1559SurchargeBasis
            let actualTips = min(maxFee - recommendedBaseFee, tips)
            let tipsSafeRange = Self.tipsSafeRangeBounds.range(around: recommendedTips)

            if actualTips < tipsSafeRange.lowerBound {
                warnings.append(.riskOfGettingStuck)
            }

            if actualTips > tipsSafeRange.upperBound {
                warnings.append(.overpricing)
            }
        case let (.legacy(_recommendedGasPrice), .legacy(_gasPrice)):
            let gasPriceSafeRange = Self.legacyGasPriceSafeRangeBounds.range(around: _recommendedGasPrice)

            if _gasPrice < gasPriceSafeRange.lowerBound {
                warnings.append(.riskOfGettingStuck)
            }

            if _gasPrice > gasPriceSafeRange.upperBound {
                warnings.append(.overpricing)
            }
        default: ()
        }

        return warnings
    }

    static func validateNonce(nonce: Int?, minimumNonce: Int?) -> [NonceError] {
        if let nonce, let minimumNonce, nonce < minimumNonce {
            return [.alreadyInUse]
        } else {
            return []
        }
    }
}

extension EvmTransactionService {
    enum GasDataWarning: Warning {
        case riskOfGettingStuck
        case overpricing

        var titledCaution: TitledCaution {
            switch self {
            case .riskOfGettingStuck:
                return TitledCaution(title: "fee_settings.warning.risk_of_getting_stuck".localized, text: "fee_settings.warning.risk_of_getting_stuck.info".localized, type: .warning)
            case .overpricing:
                return TitledCaution(title: "fee_settings.warning.overpricing".localized, text: "fee_settings.warning.overpricing.info".localized, type: .warning)
            }
        }
    }

    enum NonceError: Error {
        case alreadyInUse

        var titledCaution: TitledCaution {
            TitledCaution(
                title: "evm_send_settings.nonce.errors.already_in_use".localized,
                text: "evm_send_settings.nonce.errors.already_in_use.info".localized,
                type: .error
            )
        }

        var caution: CautionNew {
            let caution = titledCaution
            return .init(title: caution.title, text: caution.text, type: caution.type)
        }
    }

    private struct RangeBounds {
        enum BoundType {
            case factor(Float)
            case distance(Int)
            case fixed(Int)
        }

        let lower: BoundType
        let upper: BoundType

        init(lower: BoundType, upper: BoundType) {
            self.lower = lower
            self.upper = upper
        }

        func range(around center: Int, containing selected: Int? = nil) -> ClosedRange<Int> {
            var lowerBound = 0
            var upperBound = 0

            switch lower {
            case let .factor(factor): lowerBound = Int(Float(center) * factor)
            case let .distance(distance): lowerBound = center - distance
            case let .fixed(value): lowerBound = value
            }

            lowerBound = max(lowerBound, 0)

            switch upper {
            case let .factor(factor): upperBound = Int(Float(center) * factor)
            case let .distance(distance): upperBound = center + distance
            case let .fixed(value): upperBound = value
            }

            if let selected {
                lowerBound = min(lowerBound, selected)
                upperBound = max(upperBound, selected)
            }

            return lowerBound ... upperBound
        }
    }
}
