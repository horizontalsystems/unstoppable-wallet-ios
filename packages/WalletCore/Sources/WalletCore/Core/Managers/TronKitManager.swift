import Combine
import Foundation
import HdWalletKit
import MarketKit
import RxRelay
import RxSwift
import TronKit

public class TronKitManager {
    public var gaslessAccountProvider: IGaslessAccountProvider = TronKitManager.unstoppableGaslessAccountProvider

    private let disposeBag = DisposeBag()
    private let testNetManager: TestNetManager
    private let evmSyncSourceManager: EvmSyncSourceManager

    private weak var _tronKitWrapper: TronKitWrapper?

    private let tronKitCreatedRelay = PublishRelay<Void>()
    private let tronKitCreatedSubject = PassthroughSubject<Void, Never>()
    private let tronKitUpdatedRelay = PublishRelay<Void>()
    private var currentAccount: Account?

    private let queue = DispatchQueue(label: "\(AppConfig.label).tron-kit-manager", qos: .userInitiated)

    public init(testNetManager: TestNetManager, evmSyncSourceManager: EvmSyncSourceManager) {
        self.testNetManager = testNetManager
        self.evmSyncSourceManager = evmSyncSourceManager

        subscribe(disposeBag, evmSyncSourceManager.syncSourceObservable) { [weak self] blockchainType in
            self?.handleUpdatedSyncSource(blockchainType: blockchainType)
        }
    }

    private func handleUpdatedSyncSource(blockchainType: BlockchainType) {
        guard blockchainType == .tron else { return }
        queue.sync {
            guard _tronKitWrapper != nil else { return }
            _tronKitWrapper = nil
            tronKitUpdatedRelay.accept(())
        }
    }

    private func _tronKitWrapper(account: Account) throws -> TronKitWrapper {
        if let _tronKitWrapper, let currentAccount, currentAccount == account {
            return _tronKitWrapper
        }

        let network: Network = testNetManager.testNetEnabled ? .nileTestnet : .mainNet
        let address = try AccountAddress.tronAddress(account: account)
        var signer: Signer?

        switch account.type {
        case .mnemonic:
            guard let seed = account.type.mnemonicSeed else {
                throw KitWrapperError.mnemonicNoSeed
            }
            signer = try Signer.instance(seed: seed)
        case let .trcPrivateKey(data):
            // Checked by `tronAddress` above, also for a saved account.
            signer = try Signer.instance(privateKey: data)
        case .tronAddress:
            ()
        case .passkeyOwned:
            // Watch-mode: address comes from GasFreeProfile (see AccountAddress.tronAddress).
            // Sends go via GasFree submitTransfer, not TronKit.send — signer stays nil.
            ()
        default:
            throw AdapterError.unsupportedAccount
        }
        let gaslessAccount = gaslessAccountProvider.gasless(account: account)
        let rpcSource = TronRpcSourceFactory.rpcSource(
            evmRpcSource: evmSyncSourceManager.kitRpcSource(blockchainType: .tron),
            network: network,
            tronGridApiKeys: AppConfig.tronGridApiKeys
        )
        let tronKit = try TronKit.Kit.instance(
            address: address,
            network: network,
            walletId: account.id,
            rpcSource: rpcSource,
            transactionSource: .tronGrid(network: network, apiKeys: AppConfig.tronGridApiKeys),
            minLogLevel: .error,
            gaslessAccount: gaslessAccount
        )

        tronKit.start()

        let wrapper = TronKitWrapper(
            tronKit: tronKit,
            signer: signer,
            gasTokenPayment: gaslessAccount
        )

        _tronKitWrapper = wrapper
        currentAccount = account

        tronKitCreatedRelay.accept(())
        tronKitCreatedSubject.send()

        return wrapper
    }
}

extension TronKitManager {
    public var tronKitCreatedPublisher: AnyPublisher<Void, Never> {
        tronKitCreatedSubject.eraseToAnyPublisher()
    }

    var tronKitCreatedObservable: Observable<Void> {
        tronKitCreatedRelay.asObservable()
    }

    var tronKitUpdatedObservable: Observable<Void> {
        tronKitUpdatedRelay.asObservable()
    }

    public var tronKitWrapper: TronKitWrapper? {
        queue.sync {
            _tronKitWrapper
        }
    }

    func tronKitWrapper(account: Account) throws -> TronKitWrapper {
        try queue.sync {
            try _tronKitWrapper(account: account)
        }
    }
}

public class TronKitWrapper {
    public let tronKit: TronKit.Kit
    let signer: Signer?
    /// True when this wrapper serves an account that pays network fees in tokens. UI uses it to bypass
    /// the on-chain `accountActive == false` cosmetic ("not activated") for accounts whose wallet
    /// contract is not yet deployed on chain.
    let gasTokenPayment: Bool

    init(tronKit: TronKit.Kit, signer: Signer?, gasTokenPayment: Bool) {
        self.tronKit = tronKit
        self.signer = signer
        self.gasTokenPayment = gasTokenPayment
    }

    deinit {
        // Off the releasing thread: the last reference can go inside AdapterManager's queue, and stop() publishes a state
        DispatchQueue.global(qos: .utility).async { [tronKit] in tronKit.stop() }
    }

    @discardableResult
    func send(contract: Contract, feeLimit: Int?, memo: Data? = nil) async throws -> CreatedTransactionResponse {
        guard let signer else {
            throw SignerError.signerNotSupported
        }

        return try await tronKit.send(contract: contract, signer: signer, feeLimit: feeLimit, memo: memo)
    }

    func send(createdTranaction: CreatedTransactionResponse) async throws {
        guard let signer else {
            throw SignerError.signerNotSupported
        }

        try await tronKit.send(createdTransaction: createdTranaction, signer: signer)
    }
}

extension TronKitManager {
    enum KitWrapperError: Error {
        case mnemonicNoSeed
    }
}

extension TronKitWrapper {
    enum SignerError: Error {
        case signerNotSupported
    }
}

public protocol IGaslessAccountProvider {
    func gasless(account: Account) -> Bool
}

public extension TronKitManager {
    static var unstoppableGaslessAccountProvider: IGaslessAccountProvider = UnstoppableGaslessAccountProvider()
}

class UnstoppableGaslessAccountProvider: IGaslessAccountProvider {
    func gasless(account _: Account) -> Bool {
        false
    }
}
