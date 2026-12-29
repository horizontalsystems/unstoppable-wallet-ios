import BigInt
import Eip20Kit
import EvmKit
import Foundation
import GRDB
import MarketKit
import RxRelay
import RxSwift
import UniswapKit

public class EvmKitManager {
    /// Each wallet of the chain asks for the kit in turn; after a failure they fail at once instead of waiting for the
    /// database lock one after another.
    private static let openFailureCooldown: TimeInterval = 2

    private let blockchainType: BlockchainType
    let chain: Chain
    private let syncSourceManager: EvmSyncSourceManager
    private let signingKeys: AccountSigningKeys
    private let disposeBag = DisposeBag()

    private weak var _evmKitWrapper: EvmKitWrapper?

    private let evmKitCreatedRelay = PublishRelay<Void>()
    private let evmKitUpdatedRelay = PublishRelay<Void>()
    private let evmKitCreationFailedRelay = PublishRelay<String>()
    private let publicKeyStoredRelay = PublishRelay<String>()
    private(set) var currentAccount: Account?
    private var lastOpenFailure: (accountId: String, uptime: TimeInterval)?

    private let queue = DispatchQueue(label: "\(AppConfig.label).ethereum-kit-manager", qos: .userInitiated)

    init(blockchainType: BlockchainType, chain: Chain, syncSourceManager: EvmSyncSourceManager, signingKeys: AccountSigningKeys) {
        self.blockchainType = blockchainType
        self.chain = chain
        self.syncSourceManager = syncSourceManager
        self.signingKeys = signingKeys

        subscribe(disposeBag, syncSourceManager.syncSourceObservable) { [weak self] blockchainType in
            self?.handleUpdatedSyncSource(blockchainType: blockchainType)
        }
    }

    private func handleUpdatedSyncSource(blockchainType: BlockchainType) {
        guard blockchainType == self.blockchainType else {
            return
        }

        // Returned from the block, so if this is the last reference, it is released outside of `queue`.
        let previousWrapper: EvmKitWrapper? = queue.sync {
            let previousWrapper = _evmKitWrapper
            _evmKitWrapper = nil
            lastOpenFailure = nil
            return previousWrapper
        }

        // Also without a kit: the adapters are missing if it could not be opened.
        evmKitUpdatedRelay.accept(())

        withExtendedLifetime(previousWrapper) {}
    }

    /// Opens the databases of the kit. Must be called on `queue`.
    private func openKit<T>(account: Account, _ open: () throws -> T) throws -> T {
        if let lastOpenFailure, lastOpenFailure.accountId == account.id,
           ProcessInfo.processInfo.systemUptime - lastOpenFailure.uptime < Self.openFailureCooldown
        {
            // Also reported, as the failure that started the cooldown may have been caused by another caller.
            evmKitCreationFailedRelay.accept(account.id)
            throw KitWrapperError.databaseUnavailable
        }

        do {
            let result = try open()
            lastOpenFailure = nil
            return result
        } catch {
            Core.shared.logger.error("Can't open EVM kit, chain \(chain.id): \(error.storageLogDescription)")

            lastOpenFailure = (accountId: account.id, uptime: ProcessInfo.processInfo.systemUptime)
            evmKitCreationFailedRelay.accept(account.id)
            throw error
        }
    }

    /// The key the account signs with, `nil` for the accounts that have a kit without a signer, and the address of the kit.
    /// Any failure to get them for an account that signs is reported, so that `AdapterManager` tries again. When the public
    /// key was missing, `publicKeyStoredObservable` tells when it is there.
    private func signingKeyAndAddress(account: Account) throws -> (SigningKey?, EvmKit.Address) {
        guard let key = CoreKeyRefs.evm(accountType: account.type, coinType: chain.coinType) else {
            switch account.type {
            case .evmAddress, .passkeyOwned: return try (nil, AccountAddress.evmAddress(account: account, blockchainType: blockchainType))
            default: throw AdapterError.unsupportedAccount
            }
        }

        do {
            let accountId = account.id
            let signingKey = try signingKeys.signingKey(account: account, key: key, blockchainUid: blockchainType.uid) { [weak self] in
                self?.publicKeyStoredRelay.accept(accountId)
            }
            return try (signingKey, AccountAddress.evmAddress(account: account, blockchainType: blockchainType, publicKey: signingKey.publicKey))
        } catch {
            evmKitCreationFailedRelay.accept(account.id)
            throw error
        }
    }

    private func _evmKitWrapper(account: Account, blockchainType: BlockchainType) throws -> EvmKitWrapper {
        if let _evmKitWrapper, let currentAccount, currentAccount == account {
            return _evmKitWrapper
        }

        let syncSource = syncSourceManager.syncSource(blockchainType: blockchainType)

        let (signingKey, address) = try signingKeyAndAddress(account: account)

        let rpcSource = syncSourceManager.kitRpcSource(blockchainType: blockchainType)
        // The Merkle storage is opened as a part of the kit: without it a pending protected transaction would have no nonce
        // provider, syncer or decorator, so its nonce could be reused. A failure is retried like that of the kit.
        let (evmKit, merkleTransactionAdapter) = try openKit(account: account) { () throws -> (EvmKit.Kit, MerkleTransactionAdapter?) in
            let evmKit = try EvmKit.Kit.instance(
                address: address,
                chain: chain,
                rpcSource: rpcSource,
                transactionSource: syncSource.transactionSource,
                walletId: account.id,
                minLogLevel: .error
            )

            let merkleTransactionAdapter = try signingKey == nil ? nil : MerkleTransactionAdapter(
                transactionManager: evmKit.transactionManager,
                address: address,
                chain: chain,
                walletId: account.id,
                logger: nil
            )

            return (evmKit, merkleTransactionAdapter)
        }

        evmKit.set(syncers: EvmKitConfigFactory.syncers(account: account, evmKit: evmKit))
        EvmKitConfigFactory.applyDecorators(account: account, evmKit: evmKit)

        if let merkleTransactionAdapter {
            evmKit.add(nonceProvider: merkleTransactionAdapter.blockchain)
            evmKit.add(transactionSyncer: merkleTransactionAdapter.syncer)
            evmKit.add(extraDecorator: merkleTransactionAdapter.syncer)
        }

        evmKit.start()

        let wrapper = EvmKitWrapper(
            blockchainType: blockchainType,
            evmKit: evmKit,
            merkleTransactionAdapter: merkleTransactionAdapter,
            signingKey: signingKey
        )

        _evmKitWrapper = wrapper
        currentAccount = account

        evmKitCreatedRelay.accept(())

        return wrapper
    }
}

extension EvmKitManager {
    var evmKitCreatedObservable: Observable<Void> {
        evmKitCreatedRelay.asObservable()
    }

    var evmKitUpdatedObservable: Observable<Void> {
        evmKitUpdatedRelay.asObservable()
    }

    /// Emits the account id when its kit could not be created and a retry may help: its databases could not be opened, or
    /// its signing key or address could not be obtained, usually because the public key is not stored yet.
    var evmKitCreationFailedObservable: Observable<String> {
        evmKitCreationFailedRelay.asObservable()
    }

    /// Emits the account id when the public key its kit could not be created without is stored.
    var publicKeyStoredObservable: Observable<String> {
        publicKeyStoredRelay.asObservable()
    }

    var evmKitWrapper: EvmKitWrapper? {
        queue.sync {
            _evmKitWrapper
        }
    }

    /// Ends the cooldown after a failure, so an attempt requested by the user is made at once.
    func resetOpenFailure() {
        queue.sync { lastOpenFailure = nil }
    }

    public func evmKitWrapper(account: Account, blockchainType: BlockchainType) throws -> EvmKitWrapper {
        // Released after `queue.sync`, so a replaced wrapper does not stop its kit inside of `queue`.
        var previousWrapper: EvmKitWrapper?
        defer { withExtendedLifetime(previousWrapper) {} }

        return try queue.sync {
            previousWrapper = _evmKitWrapper
            return try _evmKitWrapper(account: account, blockchainType: blockchainType)
        }
    }
}

public class EvmKitWrapper {
    let blockchainType: BlockchainType
    public let evmKit: EvmKit.Kit
    let merkleTransactionAdapter: MerkleTransactionAdapter?
    private let signingKey: SigningKey?

    init(blockchainType: BlockchainType, evmKit: EvmKit.Kit, merkleTransactionAdapter: MerkleTransactionAdapter?, signingKey: SigningKey?) {
        self.blockchainType = blockchainType
        self.evmKit = evmKit
        self.merkleTransactionAdapter = merkleTransactionAdapter
        self.signingKey = signingKey
    }

    deinit {
        // The last reference may be released on the main thread or inside of a manager's queue, which must not wait for it.
        DispatchQueue.global(qos: .userInitiated).async { [evmKit] in
            evmKit.stop()
        }
    }

    var mevProtectionEnabled: Bool {
        merkleTransactionAdapter != nil
    }

    var canSign: Bool {
        signingKey != nil
    }

    /// `purpose` is what the user is asked to approve. `nil` when the account cannot sign.
    func externalSigner(purpose: SigningContext.Purpose) throws -> ExternalSigner? {
        try signingKey.map { try ExternalSigner(chain: evmKit.chain, signer: EvmSignerAdapter(signingKey: $0, purpose: purpose)) }
    }

    func sendCancel(hash: Data) async throws -> Bool {
        guard let merkleTransactionAdapter else {
            throw MerkleAdapterError.MerkleAdapterNotSupported
        }

        return try await merkleTransactionAdapter.cancel(hash: hash)
    }

    /// `beforeBroadcast` runs after the signature returned, which may have waited for the user. When it throws, nothing is sent.
    func send(
        transactionData: TransactionData,
        gasPrice: GasPrice,
        gasLimit: Int,
        privateSend: Bool,
        nonce: Int? = nil,
        purpose: SigningContext.Purpose = .transaction,
        beforeBroadcast: () throws -> Void = {}
    ) async throws -> FullTransaction {
        guard let signer = try externalSigner(purpose: purpose) else {
            throw SignerError.signerNotSupported
        }

        // Private sending is requested only for the chains that Merkle supports, see `MerkleTransactionAdapter.allowProtection`,
        // where the kit is not created without the adapter. A guard, checked before the raw transaction is fetched: never
        // sent to the public node instead.
        let privateSendAdapter: MerkleTransactionAdapter?
        if privateSend {
            guard let merkleTransactionAdapter else { throw MevProtectionError.unavailable }
            privateSendAdapter = merkleTransactionAdapter
        } else {
            privateSendAdapter = nil
        }

        let rawTransaction = try await evmKit.fetchRawTransaction(transactionData: transactionData, gasPrice: gasPrice, gasLimit: gasLimit, nonce: nonce)
        let signature = try await signer.signature(rawTransaction: rawTransaction)

        try Task.checkCancellation()
        try beforeBroadcast()

        if let privateSendAdapter {
            return try await privateSendAdapter.send(rawTransaction: rawTransaction, signature: signature)
        }

        return try await evmKit.send(rawTransaction: rawTransaction, signature: signature)
    }
}

extension EvmKitManager {
    enum KitWrapperError: Error {
        case databaseUnavailable
    }
}

extension EvmKitWrapper {
    enum SignerError: Error {
        case signerNotSupported
    }

    enum MerkleAdapterError: Error {
        case MerkleAdapterNotSupported
    }

    enum MevProtectionError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            "mev_protection.unavailable".localized
        }
    }

    public enum DecorationError: Error {
        case cantCreateDecoration
    }
}

extension Error {
    /// What may be logged about a storage error: the description of a database error may contain SQL arguments, its code does not.
    var storageLogDescription: String {
        let code = (self as? DatabaseError).map { " \($0.extendedResultCode.rawValue)" } ?? ""
        return "\(type(of: self))\(code)"
    }
}
