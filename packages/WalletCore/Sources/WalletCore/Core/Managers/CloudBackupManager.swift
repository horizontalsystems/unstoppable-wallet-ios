import Combine
import CryptoKit
import Foundation
import HsExtensions
import HsToolKit

class CloudBackupManager {
    private static let batchingInterval: TimeInterval = 1
    private static let fileExtension = ".json"
    private static let placeholderPrefix = "."
    private static let placeholderSuffix = ".icloud"

    private let directoryUrl: () -> URL?
    private let fileStorage: FileStorage
    private let appBackupProvider: AppBackupProvider
    private let logger: Logger?
    private let monitorChanges: Bool
    private let downloadsUbiquitousItems: Bool
    private let loadsOnBackgroundQueue: Bool

    /// Runs `load()`, which touches no mutable property. Every mutable property is read and written on main only.
    private let loadQueue = DispatchQueue(label: "\(AppConfig.label).cloud_backup_manager", qos: .userInitiated)
    private var isLoadRunning = false
    private var needsReload = false
    private var isRunningLoadOutdated = false

    private var metadataMonitor: MetadataMonitor?
    private var publishers = [AnyCancellable]()

    var iCloudUrl: URL? {
        directoryUrl()
    }

    /// Keyed by the file's actual name in the directory, which is what save and delete act on.
    @PostPublished private(set) var oneWalletItems = [String: WalletItem]()
    /// Keyed by the file's actual name in the directory.
    @PostPublished private(set) var fullBackupItems = [String: FullBackup]()
    @PostPublished private(set) var state = State.loading
    /// Whether the lists can be relied on. A later reload does not reset it: the lists keep their last known contents meanwhile.
    @PostPublished private(set) var listStatus = ListStatus.pending

    /// Backup names taken by a file in the directory, whether or not the file decodes or is downloaded yet.
    private var reservedNames = [String]()
    /// A digest of each listed file's bytes as read, so a delete removes only the file the item was built from.
    private(set) var fileDigests = [String: Data]()
    /// Files listed as a wallet backup that also decode as a full backup: an account-level delete must not remove them.
    private var walletFilesWithFullBackup = Set<String>()

    convenience init(ubiquityContainerIdentifier: String?, appBackupProvider: AppBackupProvider, logger: Logger?) {
        self.init(
            directoryUrl: {
                FileManager
                    .default
                    .url(forUbiquityContainerIdentifier: ubiquityContainerIdentifier)?
                    .appendingPathComponent("Documents")
            },
            appBackupProvider: appBackupProvider,
            logger: logger,
            monitorChanges: true,
            loadsOnBackgroundQueue: true
        )
    }

    /// `downloadsUbiquitousItems` asks iCloud to fetch each file, a synchronous call that may never return if the system's
    /// file provider is stuck; it is of no use for a plain directory.
    /// `firstLoadTimeout` is how long a background first load may take before `listStatus` becomes `.unknown`.
    init(directoryUrl: @escaping () -> URL?, appBackupProvider: AppBackupProvider, logger: Logger?, monitorChanges: Bool, downloadsUbiquitousItems: Bool = true, loadsOnBackgroundQueue: Bool = false, firstLoadTimeout: TimeInterval = 10) {
        self.directoryUrl = directoryUrl
        self.appBackupProvider = appBackupProvider
        self.monitorChanges = monitorChanges
        self.downloadsUbiquitousItems = downloadsUbiquitousItems
        self.loadsOnBackgroundQueue = loadsOnBackgroundQueue

        fileStorage = FileStorage(logger: logger)
        self.logger = logger

        reload()

        if loadsOnBackgroundQueue {
            DispatchQueue.main.asyncAfter(deadline: .now() + firstLoadTimeout) { [weak self] in
                guard let self, listStatus == .pending else { return }
                listStatus = .unknown
            }
        }
    }

    /// One load at a time: a request made while one runs is served by a single load after it.
    private func reload() {
        guard !isLoadRunning else {
            needsReload = true
            return
        }

        state = .loading
        logger?.log(level: .debug, message: "CloudAccountManager.state = \(state)")

        guard loadsOnBackgroundQueue else {
            apply(load())
            return
        }

        isLoadRunning = true
        loadQueue.async { [weak self] in
            guard let self else { return }
            let result = load()
            DispatchQueue.main.async { [weak self] in self?.finishLoad(result) }
        }
    }

    private func finishLoad(_ result: LoadResult) {
        isLoadRunning = false

        if isRunningLoadOutdated {
            isRunningLoadOutdated = false
        } else {
            apply(result)
        }

        if needsReload {
            needsReload = false
            reload()
        }
    }

    /// The directory was changed by the app: the running load may have read it as it was before, so drop its result and load again.
    private func discardRunningLoad() {
        guard isLoadRunning else { return }
        isRunningLoadOutdated = true
        needsReload = true
    }

    /// A load that finished just before this may have missed the new file too, so load again even when none is running.
    private func reloadAfterSave() {
        if isLoadRunning {
            discardRunningLoad()
        } else {
            reload()
        }
    }

    /// Runs on `loadQueue` in the app, so it must not touch the manager's mutable state.
    private func load() -> LoadResult {
        guard let url = directoryUrl() else {
            logger?.log(level: .debug, message: "CloudAccountManager.load, url not available.")
            return .unavailable
        }

        if downloadsUbiquitousItems {
            forceDownloadContainerFiles(url: url)
        }

        do {
            let filenames = try fileStorage.fileList(url: url)
            let items = Self.downloadItems(url: url, filenames: filenames, fileStorage: fileStorage, logger: logger)

            return .loaded(url: url, Snapshot(
                reservedNames: Self.reservedNames(filenames: filenames),
                digests: items.digests,
                walletsWithFull: items.walletsWithFull,
                wallets: items.wallets,
                fulls: items.fulls
            ))
        } catch {
            return .failed(url: url, error)
        }
    }

    /// Sets `state` last: `.success` means the items are current.
    private func apply(_ result: LoadResult) {
        switch result {
        case .unavailable:
            listStatus = .known
            state = .error(BackupError.urlNotAvailable)
        case let .failed(url, error):
            startMonitorIfNeeded(url: url)
            listStatus = .known
            state = .error(error)
        case let .loaded(url, snapshot):
            startMonitorIfNeeded(url: url)

            reservedNames = snapshot.reservedNames
            fileDigests = snapshot.digests
            walletFilesWithFullBackup = snapshot.walletsWithFull
            oneWalletItems = snapshot.wallets
            fullBackupItems = snapshot.fulls

            listStatus = .known
            state = .success
        }
        logger?.log(level: .debug, message: "CloudAccountManager.state = \(state)")
    }

    private func startMonitorIfNeeded(url: URL) {
        guard monitorChanges, metadataMonitor == nil else { return }

        // create monitor and handle its events
        let metadataMonitor = MetadataMonitor(url: url, batchingInterval: Self.batchingInterval, logger: logger)
        self.metadataMonitor = metadataMonitor
        logger?.debug("=C-MANAGER> Turn ON monitor")

        metadataMonitor.needUpdatePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                self?.reload()
            }.store(in: &publishers)
    }

    private func forceDownloadContainerFiles(url: URL) {
        // try to download new files from cloud to local cloud storage
        // ignore any errors
        do {
            let files = try fileStorage.fileList(url: url)
            for file in files {
                do {
                    try fileStorage.prepareUbiquitousItem(url: url, filename: file)
                } catch {
                    logger?.log(level: .debug, message: "CloudAccountManager.forceDownloadContainerFiles, can't prepareUbiquitousItem \(file)")
                }
            }
        } catch {
            logger?.log(level: .debug, message: "CloudAccountManager.forceDownloadContainerFiles, error: \(error)")
        }
    }

    private static func downloadItems(url: URL, filenames: [String], fileStorage: FileStorage, logger: Logger? = nil) -> (wallets: [String: WalletItem], fulls: [String: FullBackup], digests: [String: Data], walletsWithFull: Set<String>) {
        var wallets = [String: WalletItem]()
        var walletsWithFull = Set<String>()
        var fulls = [String: FullBackup]()
        var digests = [String: Data]()

        for file in filenames where file.contains(Self.fileExtension) {
            let raw: Data
            let data: JsonObjectKeyCheck.Repair
            do {
                raw = try fileStorage.read(directoryUrl: url, filename: file)
                data = try JsonObjectKeyCheck.repair(raw)
            } catch {
                logger?.log(level: .debug, message: "CloudAccountManager.downloadItems, can't read \(file). Because: \(error)")
                continue
            }

            // the file's own name stays the key: a name stored inside a V2 file is only shown, never used to find the file.
            // One type per file, in the order RestoreFileHelper.parse uses
            if let backup = try? data.decode(WalletBackup.self) {
                wallets[file] = WalletItem(name: (file as NSString).deletingPathExtension, backup: backup)
            } else if let backup = try? data.decode(CloudRestoreBackupListModule.RestoredBackup.self) {
                wallets[file] = WalletItem(name: backup.name, backup: backup.walletBackup)
            } else if let backup = try? data.decode(FullBackup.self) {
                fulls[file] = backup
            } else {
                continue
            }

            if wallets[file] != nil, (try? data.decode(FullBackup.self)) != nil {
                walletsWithFull.insert(file)
            }

            digests[file] = digest(raw)
        }

        logger?.log(level: .debug, message: "CloudAccountManager.downloadItems, read \(wallets.count + fulls.count) files")
        return (wallets, fulls, digests, walletsWithFull)
    }

    private static func digest(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    /// The backup name each file takes, compared case-insensitively: `<name>.json`, or its not yet downloaded placeholder `.<name>.json.icloud`.
    static func reservedNames(filenames: [String]) -> [String] {
        filenames.compactMap { filename in
            var filename = filename
            if filename.hasPrefix(placeholderPrefix), filename.hasSuffix(placeholderSuffix) {
                filename = String(filename.dropFirst(placeholderPrefix.count).dropLast(placeholderSuffix.count))
            }

            let name = filename as NSString
            guard name.pathExtension.lowercased() == String(fileExtension.dropFirst()) else {
                return nil
            }

            return name.deletingPathExtension
        }
    }

    static func isReserved(name: String, filenames: [String]) -> Bool {
        let name = name.lowercased()
        return reservedNames(filenames: filenames).contains { $0.lowercased() == name }
    }

    /// Lists the directory now instead of using the loaded names, which may be missing or out of date. Blocks, so call it off main;
    /// it touches no mutable property. A missing directory holds no backups; any other listing error is thrown.
    func checkNameIsFree(_ name: String) throws {
        guard let iCloudUrl else {
            throw BackupError.urlNotAvailable
        }

        let filenames: [String]
        do {
            filenames = try fileStorage.fileList(url: iCloudUrl)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return
        }

        if Self.isReserved(name: name, filenames: filenames) {
            throw BackupFilenameValidator.ValidationError.alreadyExists
        }
    }

    func save(encoded: Data, name: String) throws {
        guard let iCloudUrl else {
            throw BackupError.urlNotAvailable
        }

        let filename = name + Self.fileExtension

        do {
            // never replace a backup: the name is checked again against the directory at the moment of writing
            try fileStorage.writeNew(directoryUrl: iCloudUrl, filename: filename, data: encoded) { filenames in
                Self.isReserved(name: name, filenames: filenames)
            }
            logger?.log(level: .debug, message: "CloudAccountManager.save \(filename)")

            // backups are saved off main, and the load state is main-only
            if loadsOnBackgroundQueue {
                DispatchQueue.main.async { [weak self] in self?.reloadAfterSave() }
            }
        } catch FileStorage.StorageError.fileExists {
            logger?.log(level: .debug, message: "CloudAccountManager.save, \(filename) is taken")
            throw BackupFilenameValidator.ValidationError.alreadyExists
        } catch {
            logger?.log(level: .debug, message: "CloudAccountManager.downloadItems, can't save \(name). Because: \(error)")
            throw error
        }
    }
}

extension CloudBackupManager {
    func backedUp(uniqueId: Data) -> Bool {
        oneWalletItems.contains { _, item in item.backup.id == uniqueId.hs.hex }
    }

    /// Every backup name taken in the directory, including files that don't decode.
    var existFilenames: [String] {
        reservedNames
    }
}

extension CloudBackupManager {
    var isAvailable: Bool {
        iCloudUrl != nil
    }

    /// The first load has not finished, so empty lists do not mean there are no backups. Changes with `listStatus`.
    var isLoading: Bool {
        listStatus != .known
    }

    func save(account: Account, passphrase: String, name: String) throws {
        let backup = try appBackupProvider.encrypt(
            account: account,
            wallets: appBackupProvider.enabledWallets(account: account),
            passphrase: passphrase
        )

        do {
            let encoded = try JSONEncoder().encode(backup)
            try save(encoded: encoded, name: name)
        } catch {
            logger?.log(level: .debug, message: "CloudAccountManager.downloadItems, can't save \(name). Because: \(error)")
            throw error
        }
    }

    private func data(accountIds: [String], passphrase: String, sections: Set<BackupSection> = Set(BackupSection.allCases)) throws -> Data {
        let rawBackup = try appBackupProvider.fullBackup(accountIds: accountIds, sections: sections)
        let backup = try appBackupProvider.encrypt(raw: rawBackup, passphrase: passphrase, sections: sections)
        return try JSONEncoder().encode(backup)
    }

    func file(accountIds: [String], passphrase: String, name: String, sections: Set<BackupSection> = Set(BackupSection.allCases)) throws -> URL {
        let data = try data(accountIds: accountIds, passphrase: passphrase, sections: sections)

        // save book to temporary file
        guard let temporaryFileUrl = ContactBookManager.localUrl?.appendingPathComponent(name + ".json") else {
            throw FileStorage.StorageError.cantCreateFile
        }

        try data.write(to: temporaryFileUrl)
        return temporaryFileUrl
    }

    func file(account: Account, passphrase: String, name: String) throws -> URL {
        let wallets = try appBackupProvider.enabledWallets(account: account)
        let backup = try appBackupProvider.encrypt(account: account, wallets: wallets, passphrase: passphrase)

        let fileName = "\(name).json"
        guard let temporaryFileUrl = ContactBookManager.localUrl?.appendingPathComponent(fileName) else {
            throw FileStorage.StorageError.cantCreateFile
        }

        let data = try JSONEncoder().encode(backup)
        try data.write(to: temporaryFileUrl)
        return temporaryFileUrl
    }

    func save(accountIds: [String], passphrase: String, name: String, sections: Set<BackupSection> = Set(BackupSection.allCases)) throws {
        do {
            let encoded = try data(accountIds: accountIds, passphrase: passphrase, sections: sections)
            try save(encoded: encoded, name: name)
        } catch {
            logger?.log(level: .debug, message: "CloudAccountManager.downloadItems, can't save \(name). Because: \(error)")
            throw error
        }
    }

    func delete(uniqueId: Data) throws {
        let hex = uniqueId.hs.hex
        try delete(uniqueId: hex)
    }

    /// Deletes exactly the listed backup file, wallet or full, with this name, and only while its bytes still have `digest`:
    /// the digest of the contents the user saw, or else of the contents last read.
    func delete(filename: String, digest expectedDigest: Data? = nil) throws {
        guard let iCloudUrl else {
            throw BackupError.urlNotAvailable
        }

        guard oneWalletItems[filename] != nil || fullBackupItems[filename] != nil, let digest = expectedDigest ?? fileDigests[filename] else {
            throw BackupError.itemNotFound
        }

        let fileUrl = iCloudUrl.appendingPathComponent(filename)
        do {
            // refuses if the file at this name is no longer the one the item was read from
            try fileStorage.deleteFile(url: fileUrl) { data in
                Self.digest(data) == digest
            }

            // system will automatically updates items but after 1-2 seconds. So we need force update
            if oneWalletItems[filename] != nil {
                oneWalletItems[filename] = nil
            }
            if fullBackupItems[filename] != nil {
                fullBackupItems[filename] = nil
            }
            fileDigests[filename] = nil
            walletFilesWithFullBackup.remove(filename)

            // free the name now: the folder monitor may not report the deletion of the last file
            if let filenames = try? fileStorage.fileList(url: iCloudUrl) {
                reservedNames = Self.reservedNames(filenames: filenames)
            } else if let name = Self.reservedNames(filenames: [filename]).first, let index = reservedNames.firstIndex(of: name) {
                // only this file's entry: another file or placeholder with the same name keeps its own
                reservedNames.remove(at: index)
            }
            logger?.log(level: .debug, message: "CloudAccountManager.delete \(filename) successful")

            discardRunningLoad()
        } catch {
            logger?.log(level: .debug, message: "CloudAccountManager.delete \(filename) unsuccessful because: \(error)")
            throw error
        }
    }

    /// Deletes the account's wallet backup, and refuses when more than one file holds a backup of the account.
    func delete(uniqueId: String) throws {
        let matches = oneWalletItems.filter { _, item in item.backup.id == uniqueId }

        guard let match = matches.first else {
            throw BackupError.itemNotFound
        }

        guard matches.count == 1 else {
            throw BackupError.ambiguousItem
        }

        guard !walletFilesWithFullBackup.contains(match.key) else {
            throw BackupError.containsFullBackup
        }

        try delete(filename: match.key)
    }
}

extension CloudBackupManager {
    enum BackupError: Error {
        case urlNotAvailable
        case itemNotFound
        case ambiguousItem
        case containsFullBackup
    }

    struct WalletItem {
        /// The name shown to the user: the name stored in a V2 file, or else the filename without its extension.
        let name: String
        let backup: WalletBackup
    }

    enum State {
        case loading
        case success
        case error(Error)
    }

    enum ListStatus {
        /// the first load has not finished
        case pending
        /// the first load finished, with the lists or with an error
        case known
        /// iCloud did not answer in time; a late answer still makes it `.known`
        case unknown
    }

    private struct Snapshot {
        let reservedNames: [String]
        let digests: [String: Data]
        let walletsWithFull: Set<String>
        let wallets: [String: WalletItem]
        let fulls: [String: FullBackup]
    }

    private enum LoadResult {
        case unavailable
        case loaded(url: URL, Snapshot)
        case failed(url: URL, Error)
    }
}
