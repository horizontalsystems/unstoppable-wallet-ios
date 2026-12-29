import Combine
import Foundation
import MarketKit
import RxRelay
import RxSwift
import TronKit

public class TronKitManager {
    public var gaslessAccountProvider: IGaslessAccountProvider = TronKitManager.unstoppableGaslessAccountProvider

    private let disposeBag = DisposeBag()
    private let testNetManager: TestNetManager
    private let evmSyncSourceManager: EvmSyncSourceManager
    private let signingKeys: AccountSigningKeys

    private weak var _tronKitWrapper: TronKitWrapper?

    private let tronKitCreatedRelay = PublishRelay<Void>()
    private let tronKitCreatedSubject = PassthroughSubject<Void, Never>()
    private let tronKitUpdatedRelay = PublishRelay<Void>()
    private let tronKitCreationFailedRelay = PublishRelay<String>()
    private let publicKeyStoredRelay = PublishRelay<String>()
    private var currentAccount: Account?

    private let queue = DispatchQueue(label: "\(AppConfig.label).tron-kit-manager", qos: .userInitiated)

    public init(testNetManager: TestNetManager, evmSyncSourceManager: EvmSyncSourceManager, signingKeys: AccountSigningKeys) {
        self.testNetManager = testNetManager
        self.evmSyncSourceManager = evmSyncSourceManager
        self.signingKeys = signingKeys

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

    /// The signer of the account, `nil` for the accounts that have a kit without one, and the address of the kit. Any failure
    /// to get them for an account that signs is reported, so that `AdapterManager` tries again. When the public key was
    /// missing, `publicKeyStoredObservable` tells when it is there.
    private func signerAndAddress(account: Account) throws -> (TronSignerAdapter?, TronKit.Address) {
        guard let key = CoreKeyRefs.tron(accountType: account.type) else {
            switch account.type {
            // A passkey account is in watch mode: its address comes from the registered provider (see AccountAddress.tronAddress)
            // and its sends do not go through TronKit.send
            case .tronAddress, .passkeyOwned: return try (nil, AccountAddress.tronAddress(account: account))
            default: throw AdapterError.unsupportedAccount
            }
        }

        do {
            let accountId = account.id
            let signingKey = try signingKeys.signingKey(account: account, key: key, blockchainUid: BlockchainType.tron.uid) { [weak self] in
                self?.publicKeyStoredRelay.accept(accountId)
            }
            return try (TronSignerAdapter(signingKey: signingKey), AccountAddress.tronAddress(account: account, publicKey: signingKey.publicKey))
        } catch {
            tronKitCreationFailedRelay.accept(account.id)
            throw error
        }
    }

    private func _tronKitWrapper(account: Account) throws -> TronKitWrapper {
        if let _tronKitWrapper, let currentAccount, currentAccount == account {
            return _tronKitWrapper
        }

        let network: Network = testNetManager.testNetEnabled ? .nileTestnet : .mainNet
        let (signer, address) = try signerAndAddress(account: account)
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

    /// Emits the account id when its signing key or address could not be obtained, usually because the public key is not
    /// stored yet. A failure to open the kit itself is not reported.
    var tronKitCreationFailedObservable: Observable<String> {
        tronKitCreationFailedRelay.asObservable()
    }

    /// Emits the account id when the public key its kit could not be created without is stored.
    var publicKeyStoredObservable: Observable<String> {
        publicKeyStoredRelay.asObservable()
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
    /// `nil` when the account cannot sign.
    let signer: TronSignerAdapter?
    /// True when this wrapper serves an account that pays network fees in tokens. UI uses it to bypass
    /// the on-chain `accountActive == false` cosmetic ("not activated") for accounts whose wallet
    /// contract is not yet deployed on chain.
    let gasTokenPayment: Bool

    init(tronKit: TronKit.Kit, signer: TronSignerAdapter?, gasTokenPayment: Bool) {
        self.tronKit = tronKit
        self.signer = signer
        self.gasTokenPayment = gasTokenPayment
    }

    deinit {
        // Off the releasing thread: the last reference can go inside AdapterManager's queue, and stop() publishes a state
        DispatchQueue.global(qos: .utility).async { [tronKit] in tronKit.stop() }
    }

    @discardableResult
    func send(contract: Contract, feeLimit: Int?) async throws -> CreatedTransactionResponse {
        guard let signer else {
            throw SignerError.signerNotSupported
        }

        return try await tronKit.send(contract: contract, signer: signer, feeLimit: feeLimit)
    }

    func send(createdTranaction: CreatedTransactionResponse) async throws {
        guard let signer else {
            throw SignerError.signerNotSupported
        }

        try await tronKit.send(createdTransaction: createdTranaction, signer: signer)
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
