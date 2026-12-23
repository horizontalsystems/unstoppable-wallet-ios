import Combine
import Foundation
import GRDB
import HsToolKit
import MarketKit
import RxSwift
import WalletCore
import ZODLSwiftWalletSDK

class ZcashAdapter {
    static let minimalThreshold: Decimal = 0.0004 // minimal transparent balance to shielding

    static let defaultZip317MarginalFee = ZcashSendService.defaultZip317MarginalFee
    static let zip317MarginalFeeRange = ZcashSendService.zip317MarginalFeeRange
    static let defaultTxExpiryHeightDelta = ZcashSendService.defaultTxExpiryHeightDelta

    /// Mainnet without a registered plugin (the package's tests have no `Core`); a read before registration in the app
    /// asserts in debug builds.
    static var networkType: NetworkType {
        guard let plugin = ZcashPlugin.registered else {
            assert(ZcashTestRun.isActive, "ZcashAdapter.networkType read before ZcashPlugin is registered")
            return .mainnet
        }
        return plugin.networkType
    }

    static var defaultEndpoint: LightWalletEndpoint {
        endpoint(url: (networkType == .mainnet ? ZcashNode.defaultNodes : ZcashNode.defaultTestnetNodes)[0].url)
    }

    static func endpoint(url: URL) -> LightWalletEndpoint {
        LightWalletEndpoint(address: url.host ?? "zec.rocks", port: url.port ?? 443, secure: url.scheme != "http", streamingCallTimeoutInMillis: 10 * 60 * 60 * 1000)
    }

    private let queue = DispatchQueue(label: "\(ZcashPlugin.shared.appLabel).zcash-adapter", qos: .userInitiated)

    private let token: Token
    private let transactionSource: TransactionSource

    private let synchronizer: Synchronizer
    private let zCashAdapterStorage: ZcashAdapterStorage
    private let migrator: ZcashMigrator

    let menuAddress = ZcashShieldedAddress()
    /// The menu's view of `menuAddress`: created on first use, main thread only; one instance per adapter, so the menu
    /// observes a stable object.
    private(set) lazy var menuAddressModel = ZcashMenuAddress(source: menuAddress) { [weak self] in
        guard let self else {
            return false
        }

        return ZcashAdapter.networkType == network.networkType
    }

    /// Set when `ZcashTokenPageService.rescan` wipes this adapter, cleared only when that wipe fails: a wiped adapter
    /// stays in the adapter map until the asynchronous recreate or an account switch replaces it, and must not be wiped
    /// again. Main thread only.
    var wipedForRescan = false

    private let syncService: ZcashSyncService
    private let balanceService: ZcashBalanceService
    private let historyService: ZcashHistoryService
    private let sendService: ZcashSendService
    private let endpointService: ZcashEndpointService
    private let recordFactory: ZcashTransactionRecordFactory

    private let uniqueId: String
    private let birthday: BlockHeight
    private let initMode: ZcashInitMode
    private var logger: HsToolKit.Logger?

    private(set) var network: ZcashNetwork

    init(wallet: Wallet, restoreSettings: RestoreSettings, endpoint: LightWalletEndpoint) throws {
        logger = ZcashPlugin.shared.logger.scoped(with: "ZCashKit")
//        logger = HsToolKit.Logger(minLogLevel: .debug)

        // a mnemonic account syncs and spends; a viewing-key account only syncs
        let keys: ZcashAccountKeys
        switch wallet.account.type {
        case .mnemonic:
            guard let seed = wallet.account.type.mnemonicSeed else {
                throw AdapterError.unsupportedAccount
            }
            keys = .seed([UInt8](seed))
        case let .zcashViewingKey(ufvk):
            keys = .viewingKey(ufvk)
        default:
            throw AdapterError.unsupportedAccount
        }

        network = ZcashNetworkBuilder.network(for: Self.networkType)

        token = wallet.token
        transactionSource = wallet.transactionSource
        uniqueId = wallet.account.id

        var existingMode: ZcashInitMode?
        if let dbUrl = try? ZcashFileStore.dataDbURL(uniqueId: uniqueId, network: network),
           ZcashFileStore.exist(url: dbUrl)
        {
            existingMode = .existingWallet
        }
        switch wallet.account.origin {
        case .created:
            // The height saved at account creation (and rewritten by a rescan) wins;
            // ignoring it here made a created wallet's rescan height silently vanish.
            // A saved height older than the freshest checkpoint means the user rescanned
            // for history: sync must run in restore mode. In newWallet mode the SDK creates
            // the account from the latest BUNDLED checkpoint (it does NOT snap to the chain
            // tip — verified against SDK 2.7 sources), so a fresh wallet still scans the
            // bundled-checkpoint→tip gap, which grows as the frozen pin ages.
            if let height = restoreSettings.birthdayHeight {
                birthday = max(height, network.constants.saplingActivationHeight)
                // Account creation writes exactly newBirthdayHeight, so any other value can
                // only come from a rescan and must scan history; a height above the bundled
                // checkpoint still starts from the nearest checkpoint below it.
                initMode = existingMode ?? (birthday == Self.newBirthdayHeight(network: network) ? .newWallet : .restoreWallet)
            } else {
                birthday = Self.newBirthdayHeight(network: network)
                initMode = existingMode ?? .newWallet
            }
        case .restored:
            if let height = restoreSettings.birthdayHeight {
                birthday = max(height, network.constants.saplingActivationHeight)
            } else {
                birthday = network.constants.saplingActivationHeight
            }
            initMode = existingMode ?? .restoreWallet
        }

        // initialize DB and get cached balances
        let databaseURL = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("zCash.storage")
        let dbPool = try DatabasePool(path: databaseURL.path)
        zCashAdapterStorage = try ZcashAdapterStorage(dbPool: dbPool)
        migrator = ZcashMigrator(uniqueId: uniqueId, threshold: Self.minimalThreshold, network: network, storage: zCashAdapterStorage, logger: logger)

        let initializer = try ZcashAdapter.initializer(network: network, uniqueId: uniqueId, endpoint: endpoint)
        synchronizer = SlipstreamSynchronizer(initializer: initializer)

        balanceService = try ZcashBalanceService(uniqueId: uniqueId, storage: zCashAdapterStorage, migrator: migrator, canShield: keys.canSpend, logger: logger, queue: queue) { ZcashPlugin.registered?.request($0) }
        historyService = ZcashHistoryService(synchronizer: synchronizer, queue: queue, logger: logger)
        let terminalStore = ZcashTerminalResubmissionStore(uniqueId: uniqueId, network: network.networkType.chainName, storage: zCashAdapterStorage)
        sendService = ZcashSendService(synchronizer: synchronizer, migrator: migrator, terminalStore: terminalStore, logger: logger)
        endpointService = ZcashEndpointService(synchronizer: synchronizer, network: network, endpoint: endpoint, logger: logger)
        recordFactory = ZcashTransactionRecordFactory(token: token, transactionSource: transactionSource, migrator: migrator)

        syncService = ZcashSyncService(
            synchronizer: synchronizer,
            initializer: initializer,
            network: network,
            keys: keys,
            birthday: birthday,
            initMode: initMode,
            queue: queue,
            balanceService: balanceService,
            historyService: historyService,
            sendService: sendService,
            migrator: migrator,
            logger: logger
        )

        balanceService.syncService = syncService
        sendService.syncService = syncService
        sendService.endpointService = endpointService
        sendService.historyService = historyService
        syncService.endpointService = endpointService
        recordFactory.syncService = syncService
        prepareShieldedAddress(menuAddress)
    }

    var lastBlockHeight: Int {
        syncService.lastBlockHeight
    }

    var uAddress: UnifiedAddress? {
        syncService.uAddress
    }

    var tAddress: TransparentAddress? {
        syncService.tAddress
    }

    var areFundsSpendable: Bool {
        syncService.areFundsSpendable
    }

    var spendMode: BalanceAdapterSpendMode {
        areFundsSpendable ? .allowedWhenSyncing : .fromBalanceState
    }

    var zCashBalanceData: ZcashBalanceData {
        balanceService.zCashBalanceData
    }

    var zCashBalanceDataPublisher: AnyPublisher<ZcashBalanceData, Never> {
        balanceService.$zCashBalanceData
    }

    var balanceState: AdapterState {
        syncService.state.adapterState
    }

    var syncing: Bool {
        syncService.syncing
    }

    var isIronwoodActive: Bool {
        migrator.ironwoodActive(latestHeight: syncService.lastBlockHeight)
    }

    var isPreparing: Bool {
        syncService.isPreparing
    }

    var birthdayHeight: Int {
        syncService.birthday
    }

    func getSingleUseTransparentAddress() async throws -> SingleUseTransparentAddress? {
        guard let account = try await synchronizer.listAccounts().first else {
            throw ZcashWalletError.noReceiveAddress
        }

        return try await synchronizer.getSingleUseTransparentAddress(accountUUID: account.id)
    }

    func getCustomUnifiedAddress() async throws -> UnifiedAddress? {
        // Orchard only: ZIP 219 moves new addresses off Sapling
        try await getCustomUnifiedAddress(receivers: [.orchard]).map(Self.orchardOnly)
    }

    /// A unified address with exactly these receivers (the SDK stores a fresh diversified address on every call).
    func getCustomUnifiedAddress(receivers: Set<ReceiverType>) async throws -> UnifiedAddress? {
        guard let account = try await synchronizer.listAccounts().first else {
            throw ZcashWalletError.noReceiveAddress
        }

        return try await synchronizer.getCustomUnifiedAddress(accountUUID: account.id, receivers: receivers)
    }

    static func orchardOnly(_ address: UnifiedAddress) throws -> UnifiedAddress {
        guard try address.availableReceiverTypecodes() == [.orchard] else {
            throw ZcashWalletError.noReceiveAddress
        }
        return address
    }

    func prepareShieldedAddress(_ address: ZcashShieldedAddress) {
        address.bind(to: syncService.addressReadiness) { [weak self] in
            guard let result = try await self?.getCustomUnifiedAddress() else {
                throw ZcashWalletError.noReceiveAddress
            }
            return result.stringEncoded
        }
    }

    /// Emits whenever the wallet's ability to give an address may have changed.
    var addressReadinessPublisher: AnyPublisher<ZcashShieldedAddress.Readiness, Never> {
        syncService.addressReadiness.eraseToAnyPublisher()
    }

    /// Whether the Receive screen offers the post-quantum transparent address. False until the wallet is prepared.
    func isPostQuantumAddressAvailable() async -> Bool {
        guard let accountId = syncService.accountId else {
            return false
        }
        return await ZcashQuantumSafe.isAvailable(synchronizer: synchronizer, accountId: accountId)
    }

    /// Loads the account's post-quantum transparent address with the loader the shielded address uses: a read
    /// that precedes the wallet's chain tip fails and is repeated on the next readiness event.
    func preparePostQuantumAddress(_ address: ZcashShieldedAddress) {
        address.bind(to: syncService.addressReadiness) { [weak self] in
            guard let self, let accountId = syncService.accountId else {
                throw ZcashWalletError.noReceiveAddress
            }
            return try await ZcashQuantumSafe.address(synchronizer: synchronizer, accountId: accountId)
        }
    }

    /// Used by AdapterManager to revert the stored selection on switch failure.
    var currentEndpointURL: URL? {
        endpointService.currentEndpointURL
    }

    func isEndpointAvailable(_ endpoint: LightWalletEndpoint) async -> Bool {
        await endpointService.isEndpointAvailable(endpoint)
    }

    func switchEndpoint(_ endpoint: LightWalletEndpoint) async throws {
        try await endpointService.switchEndpoint(endpoint)
    }

    func transactionRecord(fromTransaction transaction: ZcashTransactionWrapper) -> TransactionRecord {
        recordFactory.transactionRecord(fromTransaction: transaction)
    }

    func wipe() -> AnyPublisher<Void, Error> {
        syncService.wipe()
    }
}

extension ZcashAdapter {
    static func estimateBirthdayHeight(date: Date, isMainnet: Bool = ZcashAdapter.networkType == .mainnet) -> BlockHeight {
        SDKSynchronizer.estimateBirthdayHeight(for: date, isMainnet: isMainnet)
    }

    static func estimateBirthdayTime(for height: BlockHeight, isMainnet: Bool = ZcashAdapter.networkType == .mainnet) -> UInt32 {
        SDKSynchronizer.birthdayTime(for: height, isMainnet: isMainnet)
    }

    static func addresses(for accountType: AccountType, network: ZcashNetwork) async throws -> (unified: UnifiedAddress, transparent: TransparentAddress) {
        guard let seed = accountType.mnemonicSeed else {
            throw AdapterError.unsupportedAccount
        }

        let seedData = [UInt8](seed)
        let tool = DerivationTool(networkType: network.networkType)

        guard let unifiedSpendingKey = try? tool.deriveUnifiedSpendingKey(seed: seedData, accountIndex: .zero),
              let _ = try? tool.deriveUnifiedFullViewingKey(from: unifiedSpendingKey)
        else {
            throw ZcashWalletError.cantCreateKeys
        }

        // A throwaway wallet: its databases are only needed for the address reads. The synchronizer is stopped,
        // awaited and released inside `throwawayAddresses` on every path before its files are removed
        let uniqueId = UUID().uuidString
        let result = await throwawayAddresses(seed: seedData, network: network, uniqueId: uniqueId)
        ZcashFileStore.remove(uniqueId: uniqueId)

        return try result.get()
    }

    private static func throwawayAddresses(seed: [UInt8], network: ZcashNetwork, uniqueId: String) async -> Result<(unified: UnifiedAddress, transparent: TransparentAddress), Error> {
        let synchronizer: SDKSynchronizer

        do {
            synchronizer = try SDKSynchronizer(initializer: ZcashAdapter.initializer(network: network, uniqueId: uniqueId))
        } catch {
            return .failure(error)
        }

        let result: Result<(unified: UnifiedAddress, transparent: TransparentAddress), Error>

        do {
            let prepareResult = try await synchronizer.prepare(with: seed, walletBirthday: nil, name: "", keySource: nil)
            switch prepareResult {
            case .seedRequired, .seedNotRelevant:
                throw ZcashWalletError.seedRequired
            case .success:
                break
            }

            guard let account = try await synchronizer.listAccounts().first,
                  let uAddress = try? await synchronizer.getUnifiedAddress(accountUUID: account.id),
                  let tAddress = try? await synchronizer.getTransparentAddress(accountUUID: account.id)
            else {
                throw ZcashWalletError.noReceiveAddress
            }

            result = .success((uAddress, tAddress))
        } catch {
            result = .failure(error)
        }

        await synchronizer.stopAndWait()

        return result
    }

    /// A Unified Full Viewing Key of the network the app runs on; the only key a Zcash watch account accepts
    static func isValidViewingKey(_ ufvk: String, networkType: NetworkType = ZcashAdapter.networkType) -> Bool {
        DerivationTool(networkType: networkType).isValidUnifiedFullViewingKey(ufvk)
    }

    /// The key as the wallet stores it, or nil when it is not a valid one. Bech32m allows an all-uppercase
    /// string, as a QR code encodes it, and from SDK 9.0.0 the SDK accepts one and keeps its text as given.
    /// The account is identified by that text, so the lowercase form is the one stored: otherwise one key
    /// would open two accounts.
    static func normalizedViewingKey(_ ufvk: String, networkType: NetworkType = ZcashAdapter.networkType) -> String? {
        isValidViewingKey(ufvk, networkType: networkType) ? ufvk.lowercased() : nil
    }

    private static let watchAddressLock = NSLock()
    private static var watchAddresses = [String: String]()

    /// What a viewing-key account shows where other watch accounts show their address: the default Sapling address the
    /// key derives, or its default unified address when the key has no Sapling part. Never the key itself, which hands
    /// the whole history to whoever it is pasted to. Cached, since the balance screens read it on every render
    static func watchAddress(ufvk: String) -> String? {
        let network = networkType
        let cacheKey = network.chainName + ufvk

        watchAddressLock.lock()
        defer { watchAddressLock.unlock() }

        if let address = watchAddresses[cacheKey] {
            return address
        }

        let tool = DerivationTool(networkType: network)
        guard let unifiedAddress = try? tool.deriveUnifiedAddressFrom(ufvk: ufvk) else {
            return nil
        }

        let address = (try? tool.saplingReceiver(from: unifiedAddress).stringEncoded) ?? unifiedAddress.stringEncoded
        watchAddresses[cacheKey] = address
        return address
    }

    /// Known from the key alone, before the adapter has prepared: a viewing key may leave out the transparent component
    static func hasTransparentAddress(accountType: AccountType) -> Bool {
        guard case let .zcashViewingKey(ufvk) = accountType else {
            return true
        }

        let tool = DerivationTool(networkType: networkType)
        guard let key = try? UnifiedFullViewingKey(encoding: ufvk, network: networkType),
              let components = try? tool.describeUnifiedFullViewingKey(key)
        else {
            return false
        }

        return components.hasP2pkh
    }

    /// The UFVK of the wallet's account: kept as is for a viewing key, derived from ZIP-32 account 0 for a seed
    static func unifiedFullViewingKey(accountType: AccountType) -> String? {
        switch accountType {
        case let .zcashViewingKey(ufvk):
            return ufvk
        case .mnemonic:
            guard let seed = accountType.mnemonicSeed else {
                return nil
            }

            return ZcashAccountKeys.accountZeroKeys(seed: [UInt8](seed), networkType: networkType)?.viewing.stringEncoded
        default:
            return nil
        }
    }

    private static let seedAddressLock = NSLock()
    private static var seedAddressCache = [String: (unified: String, transparent: String)]()

    /// The default unified and transparent addresses of a seed wallet, derived through a throwaway synchronizer on the
    /// first call and cached for the app session, keyed by network and viewing key (never the seed)
    private static func seedAddresses(accountType: AccountType) async throws -> (unified: String, transparent: String) {
        let network = ZcashNetworkBuilder.network(for: networkType)
        let cacheKey = unifiedFullViewingKey(accountType: accountType).map { network.networkType.chainName + $0 }

        if let cacheKey, let cached = seedAddressLock.withLock({ seedAddressCache[cacheKey] }) {
            return cached
        }

        let (uAddress, tAddress) = try await addresses(for: accountType, network: network)
        let pair = (unified: uAddress.stringEncoded, transparent: tAddress.stringEncoded)

        guard let cacheKey else {
            return pair
        }

        // two calls may miss the cache together: the first stored pair wins
        return seedAddressLock.withLock {
            if let existing = seedAddressCache[cacheKey] {
                return existing
            }
            seedAddressCache[cacheKey] = pair
            return pair
        }
    }

    /// A wallet's address without a running adapter. `.shielded` is what its receive screen shows: the default unified
    /// address of a seed wallet; for a viewing key its default Sapling address, or unified address when the key has no
    /// Sapling part. `.transparent` is the transparent address; a viewing key without a transparent component has none
    static func firstAddress(accountType: AccountType, addressType: AddressType) async throws -> String {
        switch accountType {
        case .mnemonic:
            let pair = try await seedAddresses(accountType: accountType)
            return addressType == .shielded ? pair.unified : pair.transparent
        case let .zcashViewingKey(ufvk):
            switch addressType {
            case .shielded:
                guard let address = watchAddress(ufvk: ufvk) else {
                    throw AdapterError.unsupportedAccount
                }
                return address
            case .transparent:
                guard hasTransparentAddress(accountType: accountType),
                      let unifiedAddress = viewingKeyUnifiedAddress(ufvk: ufvk),
                      let address = try? DerivationTool(networkType: networkType).transparentReceiver(from: unifiedAddress)
                else {
                    throw AdapterError.unsupportedAccount
                }
                return address.stringEncoded
            }
        default:
            throw AdapterError.unsupportedAccount
        }
    }

    /// Always a unified address, never a Sapling one: the default unified address of a seed wallet, or the one a viewing
    /// key derives with whatever receivers the key has. For swap recipients, where a Sapling address fits no rule
    static func firstUnifiedAddress(accountType: AccountType) async throws -> String {
        switch accountType {
        case .mnemonic:
            return try await seedAddresses(accountType: accountType).unified
        case let .zcashViewingKey(ufvk):
            guard let address = viewingKeyUnifiedAddress(ufvk: ufvk) else {
                throw AdapterError.unsupportedAccount
            }
            return address.stringEncoded
        default:
            throw AdapterError.unsupportedAccount
        }
    }

    private static func viewingKeyUnifiedAddress(ufvk: String) -> UnifiedAddress? {
        try? DerivationTool(networkType: networkType).deriveUnifiedAddressFrom(ufvk: ufvk)
    }
}

extension ZcashAdapter {
    static func newBirthdayHeight(network: ZcashNetwork) -> Int {
        BlockHeight.ofLatestCheckpoint(network: network)
    }

    static func initializer(network: ZcashNetwork, uniqueId: String, endpoint: LightWalletEndpoint = defaultEndpoint) throws -> Initializer {
        // One-time cleanup: promote any pre-existing per-wallet sapling params
        // ("sapling-{spend,output}_<uniqueId>.params") to the shared, wallet-agnostic
        // location so existing users don't have to re-download ~51MB.
        ZcashFileStore.migrateSharedSaplingParamsIfNeeded()

        return try Initializer(
            cacheDbURL: nil,
            fsBlockDbRoot: ZcashFileStore.fsBlockDbRootURL(uniqueId: uniqueId, network: network),
            generalStorageURL: ZcashFileStore.generalStorageURL(uniqueId: uniqueId, network: network),
            dataDbURL: ZcashFileStore.dataDbURL(uniqueId: uniqueId, network: network),
            torDirURL: ZcashFileStore.torDirURL(uniqueId: uniqueId, network: network),
            endpoint: endpoint,
            network: network,
            spendParamsURL: ZcashFileStore.spendParamsURL(),
            outputParamsURL: ZcashFileStore.outputParamsURL(),
            saplingParamsSourceURL: SaplingParamsSourceURL.default,
            alias: .custom(uniqueId),
            loggingPolicy: .noLogging,
//          loggingPolicy: .default(.debug),
            isTorEnabled: false,
            isExchangeRateEnabled: false
        )
    }

    static func clear(except excludedWalletIds: [String]) throws {
        try ZcashFileStore.clear(except: excludedWalletIds)
    }
}

extension ZcashAdapter: IAdapter {
    var isMainNet: Bool {
        network.networkType == .mainnet
    }

    func start() {
        syncService.start()
    }

    func stop() {
        syncService.stop()
    }

    func refresh() {
        syncService.refresh()
    }

    var statusInfo: [(String, Any)] {
        [
            ("Last Block Info", syncService.lastBlockHeight),
            ("Sync State", syncService.state.description),
            ("Birthday Height", birthday.description),
            ("Init Mode", initMode.description),
        ] + quantumSafeStatusInfo
    }

    /// Post-quantum funds have no screen of their own yet: the status screen is where their state can be read.
    private var quantumSafeStatusInfo: [(String, Any)] {
        let balance = balanceService.zCashBalanceData
        let state = syncService.synchronizerState

        return [
            ("Fully Scanned Height", state?.fullyScannedHeight.description ?? "N/A"),
            ("Recovering", (state?.isRecovering).map { $0 ? "yes" : "no" } ?? "N/A"),
            ("PQ Transparent Spendable", balance.quantumSafeSpendable.description),
            ("PQ Transparent Pending", (balance.quantumSafeChangePending + balance.quantumSafeValuePending).description),
        ]
    }

    var debugInfo: String {
        let zAddress = uAddress?.stringEncoded ?? "No Info"
        var balanceState = "No Balance Information yet"

        if let status = syncService.synchronizerState, let accountId = syncService.accountId {
            balanceState = """
            shielded balance (BalanceData)
                accountId: \(accountId)
                total:  \(balanceData.total.description)
                verified:  \(balanceData.available)
            unshielded balance: \(String(describing: status.accountsBalances[accountId]?.unshielded ?? Zatoshi(0)))
            """
        }
        return """
        ZcashAdapter
        z-address: \(String(describing: zAddress))
        balanceState: \(balanceState)
        """
    }
}

extension ZcashAdapter: ITransactionsAdapter {
    var lastBlockInfo: LastBlockInfo? {
        LastBlockInfo(height: syncService.lastBlockHeight, timestamp: nil)
    }

    var syncingObservable: Observable<Void> {
        syncService.balanceStateUpdatedObservable.map { _ in () }
    }

    var lastBlockUpdatedObservable: Observable<Void> {
        syncService.lastBlockUpdatedObservable
    }

    var explorerTitle: String {
        "blockchair.com"
    }

    var additionalTokenQueries: [TokenQuery] {
        []
    }

    func explorerUrl(transactionHash: String) -> String? {
        network.networkType == .mainnet ? "https://blockchair.com/zcash/transaction/" + transactionHash : nil
    }

    func transactionsObservable(token _: Token?, filter: TransactionTypeFilter, address: String?) -> Observable<[TransactionRecord]> {
        historyService.transactionsObservable
            .map { [weak self] transactions in
                transactions.compactMap { transaction -> TransactionRecord? in
                    if let address, let recipient = transaction.recipientAddress, address.lowercased() != recipient.lowercased() {
                        return nil
                    }

                    guard let record = self?.transactionRecord(fromTransaction: transaction), Self.matches(record: record, filter: filter) else {
                        return nil
                    }

                    return record
                }
            }
            .filter { !$0.isEmpty }
    }

    /// Whether a record of a live update belongs under `filter`: received payments under `.incoming`, sent ones under
    /// `.outgoing`, shielding and migration moves under `.all` only.
    static func matches(record: TransactionRecord, filter: TransactionTypeFilter) -> Bool {
        switch (record, filter) {
        case (_, .all): return true
        case (is ZcashIncomingTransactionRecord, .incoming): return true
        case (is ZcashOutgoingTransactionRecord, .outgoing): return true
        default: return false
        }
    }

    func transactionsSingle(paginationData: String?, token _: Token?, filter: TransactionTypeFilter, address: String?, limit: Int) -> Single<[TransactionRecord]> {
        historyService.transactionsSingle(paginationData: paginationData, filter: filter, descending: true, address: address, limit: limit).map { [weak self] txs in
            txs.compactMap { self?.transactionRecord(fromTransaction: $0) }
        }
    }

    func allTransactionsAfter(paginationData: String?) -> Single<[TransactionRecord]> {
        historyService.transactionsSingle(paginationData: paginationData, filter: .all, descending: false, address: nil, limit: nil).map { [weak self] txs in
            txs.compactMap { self?.transactionRecord(fromTransaction: $0) }
        }
    }

    func rawTransaction(hash: String) -> String? {
        historyService.rawTransaction(hash: hash)
    }
}

extension ZcashAdapter: IBalanceAdapter {
    var balanceStateUpdatedObservable: Observable<AdapterState> {
        syncService.balanceStateUpdatedObservable
    }

    var balanceStateUpdatedPublisher: AnyPublisher<AdapterState, Never> {
        syncService.balanceStateUpdatedPublisher
    }

    var stallSignalPublisher: AnyPublisher<Void, Never> {
        syncService.stallSignalPublisher
    }

    var balanceData: BalanceData {
        balanceService.balanceData
    }

    var balanceDataUpdatedObservable: Observable<BalanceData> {
        balanceService.balanceDataUpdatedObservable
    }
}

extension ZcashAdapter: MigrationHistoryClearing {}

extension ZcashAdapter: IDepositAdapter {
    var receiveAddress: DepositAddress {
        uAddress.map { DepositAddress($0.stringEncoded) } ?? .unavailable
    }

    var receiveAddressPublisher: AnyPublisher<DataStatus<DepositAddress>, Never> {
        syncService.receiveAddressPublisher
    }
}

extension ZcashAdapter {
    enum AddressType {
        case shielded
        case transparent
    }

    struct TransferOutput {
        let amount: Decimal
        let address: Recipient
        let memo: Memo?
    }

    var availableBalance: Decimal {
        max(0, balanceData.available)
    }

    /// What a form offers to spend: the available balance, which counts the post-quantum funds a payment can
    /// spend now. A payment draws on them, with a warning, only when the private funds do not cover it.
    var sendableBalance: Decimal {
        availableBalance
    }

    func sendProposal(
        amount: Decimal,
        address: Recipient,
        memo: Memo?,
        zip317MarginalFee: Zatoshi = ZcashAdapter.defaultZip317MarginalFee
    ) async throws -> Proposal {
        try await sendService.sendProposal(amount: amount, address: address, memo: memo, zip317MarginalFee: zip317MarginalFee)
    }

    /// The proposal that sends everything the Send form offers, and the amount it pays.
    func maxSendProposal(address: Recipient, memo: Memo?) async throws -> ZcashMaxSend.Resolved<Proposal> {
        try await sendService.maxSendProposal(balance: sendableBalance, address: address, memo: memo)
    }

    func sendProposal(
        outputs: [TransferOutput],
        zip317MarginalFee: Zatoshi = ZcashAdapter.defaultZip317MarginalFee
    ) async throws -> Proposal {
        try await sendService.sendProposal(outputs: outputs, zip317MarginalFee: zip317MarginalFee)
    }

    func shieldProposal(
        threshold: Decimal,
        address: Recipient?,
        memo: Memo?,
        zip317MarginalFee: Zatoshi = ZcashAdapter.defaultZip317MarginalFee
    ) async throws -> Proposal? {
        try await sendService.shieldProposal(threshold: threshold, address: address, memo: memo, zip317MarginalFee: zip317MarginalFee)
    }

    func validate(address: String, checkSendToSelf: Bool = true) throws -> AddressType {
        if checkSendToSelf, uAddress?.stringEncoded.lowercased() == address.lowercased() || tAddress?.stringEncoded == address.lowercased() {
            throw ZcashAppError(reason: .sendToSelf)
        }

        let recipient: Recipient
        do {
            recipient = try Recipient(address, network: network.networkType)
        } catch {
            // FIXME: Should this be handled another way? logged? how?
            throw AppError.addressInvalid
        }

        // A TEX address (ZIP 320) re-encodes a transparent P2PKH receiver, so its output is
        // transparent and carries no memo, as `Recipient.isTransparent` and Android already say.
        switch recipient {
        case .transparent, .tex:
            return .transparent
        case .sapling, .unified: // I'm keeping changes to the minimum. Unified Address should be treated as a different address type which will include some shielded pool and possibly others as well.
            // A unified address with a post-quantum receiver and no Orchard or Sapling one is paid through a
            // transparent output: public, and without a memo.
            if ZcashQuantumSafe.isPostQuantumTransparent(recipient, networkType: network.networkType) {
                return .transparent
            }
            try Self.checkSaplingDeposit(to: recipient, latestHeight: syncService.lastBlockHeight, networkType: network.networkType)
            return .shielded
        }
    }

    /// ZIP 219: a recipient this wallet can pay only through a Sapling receiver. A Unified Address
    /// with an Orchard receiver is paid through it; one without is paid through Sapling even when
    /// it also has a transparent receiver.
    static func isSaplingOnly(_ recipient: Recipient) -> Bool {
        switch recipient {
        case .sapling:
            return true
        case let .unified(address):
            guard let typecodes = try? address.availableReceiverTypecodes() else { return false }
            return typecodes.contains(.sapling) && !typecodes.contains(.orchard)
        case .transparent, .tex:
            return false
        }
    }

    static func checkSaplingDeposit(to recipient: Recipient, latestHeight: Int, networkType: NetworkType) throws {
        if isSaplingOnly(recipient), saplingDepositsClosed(latestHeight: latestHeight, networkType: networkType) {
            throw ZcashAppError(reason: .saplingDepositsClosed)
        }
    }

    /// Consensus branches under which ZIP 219 forbids moving new value into the Sapling pool.
    /// A later upgrade keeps the rule: add its branch id here with the SDK that introduces it.
    static let saplingDepositsClosedBranchIDs: Set<ConsensusBranchID> = [0x42E1_3092] // NU8

    /// The wallet funds payments from Orchard, Ironwood or transparent value, so from NU8 a payment
    /// to a Sapling-only recipient (`isSaplingOnly`) is a deposit no block accepts. Judged for the next block, the
    /// earliest one a new transaction can be mined in; an unknown height (0) refuses nothing.
    static func saplingDepositsClosed(latestHeight: Int, networkType: NetworkType) -> Bool {
        guard latestHeight > 0,
              let branchID = SDKSynchronizer.consensusBranchID(at: latestHeight + 1, networkType: networkType)
        else {
            return false
        }
        return saplingDepositsClosedBranchIDs.contains(branchID)
    }

    func sendSingle(
        amount: Decimal,
        address: Recipient,
        memo: Memo?,
        zip317MarginalFee: Zatoshi = ZcashAdapter.defaultZip317MarginalFee
    ) -> Single<Void> {
        sendService.sendSingle(amount: amount, address: address, memo: memo, zip317MarginalFee: zip317MarginalFee)
    }

    func send(
        amount: Decimal,
        address: Recipient,
        memo: Memo?,
        zip317MarginalFee: Zatoshi = ZcashAdapter.defaultZip317MarginalFee
    ) async throws {
        try await sendService.send(amount: amount, address: address, memo: memo, zip317MarginalFee: zip317MarginalFee)
    }

    @discardableResult func send(
        proposal: Proposal,
        zip317MarginalFee: Zatoshi = ZcashAdapter.defaultZip317MarginalFee,
        allowsQuantumSafe: Bool = false
    ) async throws -> String? {
        try await sendService.send(proposal: proposal, zip317MarginalFee: zip317MarginalFee, allowsQuantumSafe: allowsQuantumSafe)
    }

    func migrationProposal() async throws -> (amount: Decimal, fee: Decimal) {
        try await sendService.migrationProposal()
    }

    /// the shield step of the send and swap forms (spec 2026-10-14 §5.2)
    func latestOwnTransaction(lastBlockHeight: Int) -> ZcashTransactionWrapper? {
        historyService.transactionPool?.latestOwnTransaction(lastBlockHeight: lastBlockHeight)
    }

    func latestShielding(lastBlockHeight: Int) -> ZcashTransactionWrapper? {
        historyService.transactionPool?.latestShielding(lastBlockHeight: lastBlockHeight)
    }

    func noteShieldingSent(transactionHash: String) {
        historyService.noteShieldingSent(transactionHash: transactionHash)
    }

    var sentShieldingPending: Bool {
        historyService.sentShieldingPending
    }

    func clearMigrationHistory() {
        migrator.clearOnWipe()
    }

    func performMigration() async throws -> String? {
        try await sendService.performMigration()
    }

    func recipient(from stringEncodedAddress: String) -> ZODLSwiftWalletSDK.Recipient? {
        try? Recipient(stringEncodedAddress, network: network.networkType)
    }

    func resubmitPendingTransactions() async {
        await sendService.resubmitPendingTransactions()
    }

    static func isResubmissionCandidate(isSentTransaction: Bool, minedHeight: BlockHeight?, hasRaw: Bool, expiryHeight: BlockHeight?, latestHeight: BlockHeight) -> Bool {
        ZcashSendService.isResubmissionCandidate(isSentTransaction: isSentTransaction, minedHeight: minedHeight, hasRaw: hasRaw, expiryHeight: expiryHeight, latestHeight: latestHeight)
    }
}

class ZcashAddressValidator {
    /// ZIP 219 for an address typed or scanned without a live adapter's own validation.
    enum SaplingOnlyRule {
        /// a payment the wallet makes now: refused from NU8, judged at the latest known height
        case fromNu8(latestHeight: () -> Int)
        /// a payout someone else makes later (swap recipient): refused already
        case always
    }

    private let network: ZcashNetwork
    private let saplingOnlyRule: SaplingOnlyRule

    init(network: ZcashNetwork, saplingOnlyRule: SaplingOnlyRule) {
        self.network = network
        self.saplingOnlyRule = saplingOnlyRule
    }

    /// `applySaplingRule`: a reason to refuse a well-formed address, so the parser chain applies it
    /// in `handle` (where the form shows it) and not in `isValid`
    func validate(address: String, applySaplingRule: Bool = true) throws -> Recipient {
        let recipient: Recipient
        do {
            recipient = try Recipient(address, network: network.networkType)
        } catch {
            // FIXME: Should this be handled another way? logged? how?
            throw AppError.addressInvalid
        }

        guard applySaplingRule else {
            return recipient
        }

        switch saplingOnlyRule {
        case let .fromNu8(latestHeight):
            try ZcashAdapter.checkSaplingDeposit(to: recipient, latestHeight: latestHeight(), networkType: network.networkType)
        case .always:
            if ZcashAdapter.isSaplingOnly(recipient) {
                throw ZcashAppError(reason: .saplingDepositsClosed)
            }
        }

        return recipient
    }
}

extension Recipient {
    var isTransparent: Bool {
        switch self {
        case .tex, .transparent: return true
        case .sapling, .unified: return false
        }
    }
}

enum ZCashAdapterState: Equatable {
    case idle
    case preparing
    case synced
    case syncing(progress: Int?, remaining: Int?, lastBlockDate: Date?)
    case notSynced(error: Error)

    static func == (lhs: ZCashAdapterState, rhs: ZCashAdapterState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle): return true
        case (.preparing, .preparing): return true
        case (.synced, .synced): return true
        case let (.syncing(lProgress, lRemaining, lLastBlockDate), .syncing(rProgress, rRemaining, rLastBlockDate)): return lProgress == rProgress && lRemaining == rRemaining && lLastBlockDate == rLastBlockDate
        case (.notSynced, .notSynced): return true
        default: return false
        }
    }

    var adapterState: AdapterState {
        switch self {
        case .idle: return .customSyncing(main: "Starting...", secondary: nil, progress: nil)
        case .preparing: return .customSyncing(main: "Preparing...", secondary: nil, progress: nil)
        case .synced: return .synced
        case let .syncing(progress, remaining, lastDate): return .syncing(progress: progress, remaining: remaining, lastBlockDate: lastDate)
        case let .notSynced(error): return .notSynced(error: error.localizedDescription)
        }
    }

    var description: String {
        switch self {
        case .idle: return "Idle"
        case .preparing: return "Preparing..."
        case .synced: return "Synced"
        case let .syncing(progress, _, lastDate): return "Syncing: progress = \(progress?.description ?? "N/A"), lastBlockDate: \(lastDate?.description ?? "N/A")"
        case let .notSynced(error): return "Not synced \(error.localizedDescription)"
        }
    }

    var isPrepairing: Bool {
        switch self {
        case .preparing: return true
        default: return false
        }
    }

    var isNotSynced: Bool {
        if case .notSynced = self {
            return true
        }
        return false
    }
}

/// SDK 4.x derives the init flow itself (nil birthday = new wallet); this stays for the
/// birthday-vs-nil decision in prepare and for status info.
enum ZcashInitMode {
    case newWallet
    case existingWallet
    case restoreWallet

    var description: String {
        switch self {
        case .newWallet: return "New Wallet"
        case .existingWallet: return "Existing Wallet"
        case .restoreWallet: return "Restored Wallet"
        }
    }
}

extension Zip32AccountIndex {
    static let zero: Self = .init(0)
}
