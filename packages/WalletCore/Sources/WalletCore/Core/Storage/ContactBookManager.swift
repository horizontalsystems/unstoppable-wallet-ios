import CloudKit
import Combine
import Foundation
import HsToolKit
import MarketKit
import ObjectMapper

public class ContactBookManager {
    private static let batchingInterval: TimeInterval = 1
    static let filename = "Contacts.json"

    static let localUrl = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)

    private let ubiquityContainerIdentifier: String?

    private var monitorCancellables = Set<AnyCancellable>()

    private let localStorage: LocalStorage
    private let helper: ContactBookHelper
    private let logger: Logger?

    var remoteSync: Bool {
        get {
            localStorage.remoteContactsSync
        }
        set {
            if localStorage.remoteContactsSync != newValue {
                localStorage.remoteContactsSync = newValue
                cloudQueue.async { [weak self] in self?.updateRemoteStorage() }
            }
        }
    }

    /// All iCloud sync work runs here: its calls wait for the system's file provider and may never return.
    private let cloudQueue = DispatchQueue(label: "\(AppConfig.label).contact_book_cloud", qos: .utility)

    /// Makes each change of the local book (read, change, save, store) indivisible, so a merge and an edit never overwrite each other.
    /// Never held during iCloud calls or while sending. Lock order: `editLock`, then `stateLock`.
    private let editLock = NSLock()

    /// Guards the stored values below, written from `cloudQueue` and from main. Never held while sending.
    private let stateLock = NSLock()
    private var storedICloudError: Error?
    private var storedState: DataStatus<ContactBook> = .loading

    /// Used on `cloudQueue` only.
    private var metadataMonitor: MetadataMonitor?

    /// Used on `cloudQueue` only. Whether the iCloud book may be overwritten: it was merged into the local one, or there is
    /// nothing in it to lose (no file, or one that cannot be parsed). A file that could not be read is not merged.
    private var isRemoteMerged = false

    /// Used on `cloudQueue` only, after `init`. When the iCloud book was last seen to hold every local change; later local changes
    /// survive a book with a higher version. Kept in memory: changes made before launch do not.
    private var lastFullMergeTime = Date().timeIntervalSince1970

    private let iCloudErrorSubject = CurrentValueSubject<Error?, Never>(nil)
    private(set) var iCloudError: Error? {
        get {
            stateLock.withLock { storedICloudError }
        }
        set {
            stateLock.withLock { storedICloudError = newValue }
            iCloudErrorSubject.send(newValue)
        }
    }

    private let addressesAddedSubject = PassthroughSubject<[String], Never>()
    private let stateSubject = PassthroughSubject<DataStatus<ContactBook>, Never>()
    private(set) var state: DataStatus<ContactBook> {
        get {
            stateLock.withLock { storedState }
        }
        set {
            stateLock.withLock { storedState = newValue }
            stateSubject.send(newValue)
        }
    }

    private let fileStorage = FileStorage()

    let localUrl: URL?
    var iCloudUrl: URL? {
        FileManager
            .default
            .url(forUbiquityContainerIdentifier: ubiquityContainerIdentifier)?
            .appendingPathComponent("Documents")
    }

    public init(localStorage: LocalStorage, ubiquityContainerIdentifier: String?, helper: ContactBookHelper, logger: Logger? = nil) {
        self.ubiquityContainerIdentifier = ubiquityContainerIdentifier

        logger?.debug("=C-MANAGER> INIT")
        self.localStorage = localStorage
        self.helper = helper
        localUrl = ContactBookManager.localUrl
        self.logger = logger

        logger?.debug("=C-MANAGER> Want to Sync LocalFile")

        // the local book is ready when init returns; the iCloud copy is merged into it later
        syncLocalFile()
        cloudQueue.async { [weak self] in self?.updateRemoteStorage() }
    }

    ///  ================================ LOCAL ==================================================== //
    /// Runs only from `init`, before anything else can change the book, so it does not take `editLock`.
    private func syncLocalFile() {
        state = .loading
        guard let localUrl else {
            state = .failed(ContactBookManager.StorageError.localUrlNotAvailable)
            return
        }

        logger?.debug("=C-MANAGER> SYNC")
        do {
            let data = try fileStorage
                .read(directoryUrl: localUrl, filename: Self.filename)
            logger?.debug("=C-MANAGER> FOUND LOCAL: \(data.count)")
            sync(localData: data)
        } catch {
            logger?.debug("=C-MANAGER> FOUND LOCAL ERROR: \(error)")
            sync(localError: error)
        }
    }

    private func sync(localData: Data) {
        // use local data as base contact data. Parse contacts and store it in state if possible
        do {
            let contactBook = try parse(data: localData)
            logger?.debug("=C-MANAGER> Found LOCAL CONTACTS: \(contactBook.contacts.count)")

            state = .completed(contactBook)
        } catch {
            guard let localUrl else {
                state = .failed(ContactBookManager.StorageError.localUrlNotAvailable)
                return
            }

            // if file can't be parsed we need delete it and show empty book
            do {
                _ = try fileStorage.deleteFile(url: localUrl)
                logger?.debug("=C-MANAGER> REMOVE BROKEN file")
                sync(localData: Data())
            } catch {
                logger?.debug("=C-MANAGER> Can't remove broken local file")
                sync(localError: error)
            }
        }
    }

    private func sync(localError: Error) {
        let localError = localError as NSError // code = 260 "No such file or directory"

        if localError.domain == NSCocoaErrorDomain,
           localError.code == 260
        {
            sync(localData: Data())
            return
        }

        // todo. analyze if need check global data before failing
        state = .failed(localError)
    }

    /// ================================== REMOTE =================================================== //
    /// Runs on `cloudQueue`. The local book is read only after iCloud has answered: it can be edited while the call waits.
    /// An earlier `iCloudError` stays until the book is merged.
    private func syncRemoteStorage() {
        isRemoteMerged = false

        guard remoteSync, state.data != nil else { return }

        guard let iCloudUrl else {
            iCloudError = StorageError.cloudUrlNotAvailable
            return
        }

        logger?.debug("=C-MANAGER> Try read remote book")

        try? fileStorage.prepareUbiquitousItem(url: iCloudUrl, filename: Self.filename)
        let result = Result { try fileStorage.read(directoryUrl: iCloudUrl, filename: Self.filename) }

        // sync can be turned off while iCloud answers
        guard remoteSync else { return }

        switch result {
        case let .success(data):
            logger?.debug("=C-MANAGER> Found remote data: \(data.count)")
            merge(iCloudData: data)
        case let .failure(error):
            logger?.debug("=C-MANAGER> Found error: \(error)")
            handle(iCloudReadError: error)
        }
    }

    private func merge(iCloudData: Data) {
        guard let localUrl else { return }

        logger?.debug("=C-MANAGER> Try to parse remote data")
        let remoteContactBook: ContactBook
        do {
            remoteContactBook = try parse(data: iCloudData)
        } catch {
            // a broken file stays an error until the next upload replaces it
            isRemoteMerged = true
            iCloudError = error
            return
        }
        logger?.debug("=C-MANAGER> Found remote contacts: \(remoteContactBook.contacts.count)")

        do {
            var needsUpload = false
            // taken before the local book is read: a change made in between counts as newer
            let mergeTime = Date().timeIntervalSince1970

            // a failed save leaves the local book as it is and is reported as a sync error
            try changeLocalBook(url: localUrl, failsState: false) { localBook in
                guard let localBook else { throw StorageError.notReady }

                switch helper.resolved(lhs: localBook, rhs: remoteContactBook, lhsChangesAfter: lastFullMergeTime) {
                case .equal:
                    logger?.debug("=C-MANAGER> Same files no need to do")
                    return nil
                case .left:
                    logger?.debug("=C-MANAGER> Local book is up to date. Save to icloud")
                    needsUpload = true
                    return nil
                case .right:
                    logger?.debug("=C-MANAGER> Remote book is up to date. Save to local")
                    return (remoteContactBook, addedAddresses(in: remoteContactBook.contacts, comparedTo: localBook.contacts))
                case let .merged(book):
                    logger?.debug("=C-MANAGER> Merged. Save to both")
                    needsUpload = true
                    return (book, addedAddresses(in: book.contacts, comparedTo: localBook.contacts))
                }
            }

            isRemoteMerged = true
            clearICloudError()

            if needsUpload {
                // iCloud has the local changes only once the upload lands; the next merge confirms it
                scheduleSaveToICloud()
            } else {
                lastFullMergeTime = mergeTime
            }
        } catch {
            iCloudError = error
        }
    }

    private func handle(iCloudReadError error: Error) {
        let error = error as NSError

        if error.domain == NSCocoaErrorDomain,
           error.code == 260
        { // code = 260 "No such file or directory"
            logger?.debug("=C-MANAGER> no file in icloud. Try to save local to icloud")
            isRemoteMerged = true
            clearICloudError()

            // we need to try save local contacts to iCloud file
            if let localBook = state.data, !localBook.contacts.isEmpty {
                scheduleSaveToICloud()
            }
            return
        }

        iCloudError = error
    }

    private func clearICloudError() {
        if iCloudError != nil {
            iCloudError = nil
        }
    }

    private func scheduleSaveToICloud() {
        cloudQueue.async { [weak self] in self?.saveToICloud() }
    }

    /// Runs on `cloudQueue` and writes the book as it is now, so writes cannot land out of order. The write itself never changes `state`; a retried merge can.
    private func saveToICloud() {
        guard remoteSync else { return }

        // never write over a book that was not merged: try the merge again, and go on only if the iCloud book may be overwritten now.
        // the merge may schedule a save as well, which then writes the same book once more
        if !isRemoteMerged {
            syncRemoteStorage()
            guard isRemoteMerged else { return }
        }

        guard let iCloudUrl else {
            isRemoteMerged = false
            iCloudError = StorageError.cloudUrlNotAvailable
            return
        }

        // read once, so that updates are enabled on the monitor they were disabled on
        let monitor = metadataMonitor
        monitor?.disableUpdates()
        defer { monitor?.enableUpdates() }

        // looking up the container can take long: take the book right before writing
        guard let book = state.data else { return }

        logger?.debug("=C-MANAGER> Save to icloud")
        do {
            // sync can be turned off while the write waits for its turn
            if try write(book, to: iCloudUrl, isAllowed: { remoteSync }) {
                clearICloudError()
            }
        } catch {
            logger?.debug("=C-MANAGER> Can't save to icloud: \(error)")
            iCloudError = error
        }
    }

    private func updateRemoteStorage() {
        logger?.debug("=C-MANAGER> UPDATE REMOTE: \(remoteSync)")
        monitorCancellables.forEach { cancellable in cancellable.cancel() }
        monitorCancellables.removeAll()
        isRemoteMerged = false

        // check url available
        guard let iCloudUrl else {
            logger?.debug("=C-MANAGER> UPDATE REMOTE: Has Error: \(iCloudError.map { "\($0)" } ?? "nil")!")
            iCloudError = StorageError.cloudUrlNotAvailable
            metadataMonitor = nil

            return
        }
        iCloudError = nil

        if localStorage.remoteContactsSync {
            // create monitor and handle its events
            let metadataMonitor = MetadataMonitor(url: iCloudUrl, filenames: [Self.filename], batchingInterval: Self.batchingInterval, logger: logger)
            self.metadataMonitor = metadataMonitor
            logger?.debug("=C-MANAGER> Turn ON monitor")
            metadataMonitor.needUpdatePublisher
                .receive(on: cloudQueue)
                .sink { [weak self] in
                    self?.logger?.debug("=C-MANAGER> Monitor Want to Sync iCloudStorage")
                    self?.syncRemoteStorage()
                }
                .store(in: &monitorCancellables)

            syncRemoteStorage() // sometimes monitor not ask to check icloud file, but we need to check it for first time
        } else {
            logger?.debug("=C-MANAGER> Turn Off Monitor")
            metadataMonitor = nil
        }
    }

    private func parse(data: Data) throws -> ContactBook {
        logger?.debug("=C-MANAGER> Parse Data to ContactBook")
        // check empty data
        guard !data.isEmpty else {
            logger?.debug("=C-MANAGER> DataEmpty")
            return .empty
        }

        // try to create json with parsed data
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            logger?.debug("=C-MANAGER> CANT PARSE")
            throw StorageError.cantParseData
        }

        return try Mapper<ContactBook>().map(JSON: json)
    }

    private func addedAddresses(in contacts: [Contact], comparedTo previousContacts: [Contact]) -> [String] {
        let previousAddresses = Set(previousContacts.flatMap(\.addresses).map { $0.address.lowercased() })
        let addresses = Set(contacts.flatMap(\.addresses).map { $0.address.lowercased() })
        return Array(addresses.subtracting(previousAddresses))
    }

    /// Returns whether the book was written: `isAllowed` is asked at the moment of writing.
    @discardableResult private func write(_ book: ContactBook, to url: URL, isAllowed: () -> Bool = { true }) throws -> Bool {
        guard let jsonData = try? JSONSerialization.data(withJSONObject: book.toJSON()) else {
            throw StorageError.cantParseData
        }

        logger?.debug("=C-MANAGER> Save Book to Url: \(url.path)")
        return try fileStorage.write(directoryUrl: url, filename: Self.filename, data: jsonData, isAllowed: isAllowed)
    }

    /// Saves the book returned by `change` and stores it as `state`, with no other change in between; `nil` leaves the book as it is.
    /// `failsState` tells whether a failed file write is shown as a failed `state` or thrown.
    private func changeLocalBook(url: URL, failsState: Bool, _ change: (ContactBook?) throws -> (book: ContactBook, addedAddresses: [String])?) throws {
        let addedAddresses: [String]? = try editLock.withLock {
            guard let result = try change(state.data) else { return nil }

            do {
                try write(result.book, to: url)
            } catch let error where failsState && !(error is StorageError) {
                stateLock.withLock { storedState = .failed(error) }
                return []
            }

            stateLock.withLock { storedState = .completed(result.book) }
            return result.addedAddresses
        }

        guard let addedAddresses else { return }

        // the current value: another change may have been stored since
        stateSubject.send(state)
        if !addedAddresses.isEmpty {
            addressesAddedSubject.send(addedAddresses)
        }
    }
}

extension ContactBookManager {
    var addressesAddedPublisher: AnyPublisher<[String], Never> {
        addressesAddedSubject.eraseToAnyPublisher()
    }

    var statePublisher: AnyPublisher<DataStatus<ContactBook>, Never> {
        stateSubject.eraseToAnyPublisher()
    }

    var iCloudErrorPublisher: AnyPublisher<Error?, Never> {
        iCloudErrorSubject.eraseToAnyPublisher()
    }

    var all: [Contact]? {
        state.data?.contacts
    }

    func contacts(blockchainUid: String?) -> [Contact] {
        all?.by(blockchainUid: blockchainUid) ?? []
    }

    func name(blockchainType: BlockchainType, address: String) -> String? {
        if let contact = all?.first(where: { contact in
            !contact.addresses
                .filter { $0.blockchainUid == blockchainType.uid && $0.address.lowercased() == address.lowercased() }.isEmpty
        }) {
            return contact.name
        }

        return nil
    }

    func update(contact: Contact) throws {
        guard let localUrl else {
            state = .failed(ContactBookManager.StorageError.localUrlNotAvailable)
            return
        }

        try changeLocalBook(url: localUrl, failsState: true) { book in
            guard let book else { throw StorageError.notReady }

            // stamped under the lock: an edit saved after a merge must be newer than that merge
            let contact = Contact(uid: contact.uid, modifiedAt: Date().timeIntervalSince1970, name: contact.name, addresses: contact.addresses)

            let previousContact = book.contacts.first { $0.uid == contact.uid }
            let addresses = addedAddresses(in: [contact], comparedTo: previousContact.map { [$0] } ?? [])
            return (helper.update(contact: contact, book: book), addresses)
        }
        if remoteSync {
            scheduleSaveToICloud()
        }
    }

    func delete(_ contactUid: String) throws {
        guard let localUrl else {
            state = .failed(ContactBookManager.StorageError.localUrlNotAvailable)
            return
        }

        try changeLocalBook(url: localUrl, failsState: true) { book in
            guard let book else { throw StorageError.notReady }
            return (helper.remove(contactUid: contactUid, book: book), [])
        }
        if remoteSync {
            scheduleSaveToICloud()
        }
    }

    // Backup and restore section

    func backupContacts(from url: URL) throws -> [BackupContact] {
        let data = try FileManager.default.contentsOfFile(coordinatingAccessAt: url)

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let contacts = try? json.map({ try Mapper<BackupContact>().map(JSON: $0) })
        else {
            throw StorageError.cantParseData
        }

        return contacts
    }

    func restore(contacts: [BackupContact], mergePolitics: MergePolitics) throws {
        guard let localUrl else {
            state = .failed(ContactBookManager.StorageError.localUrlNotAvailable)
            return
        }

        try changeLocalBook(url: localUrl, failsState: true) { book in
            let resolved: ContactBook

            switch mergePolitics {
            case .replace:
                resolved = helper.contactBook(contacts: contacts, lastVersion: book?.version)
            case .insert:
                resolved = helper.insert(contacts: contacts, book: book)
            }

            return (resolved, addedAddresses(in: resolved.contacts, comparedTo: book?.contacts ?? []))
        }
        if remoteSync {
            scheduleSaveToICloud()
        }
    }

    var backupContactBook: BackupContactBook? {
        state.data.map { helper.backupContactBook(contactBook: $0) }
    }
}

extension ContactBookManager {
    static func encrypt(contacts: [BackupContact], passphrase: String) throws -> BackupCrypto {
        let encoder = JSONEncoder()
        let data = try encoder.encode(contacts)
        return try BackupCrypto.encrypt(data: data, passphrase: passphrase)
    }

    static func decrypt(crypto: BackupCrypto, passphrase: String) throws -> [BackupContact] {
        let data = try crypto.decrypt(passphrase: passphrase)
        try JsonObjectKeyCheck.validate(data)
        let decoder = JSONDecoder()
        return try decoder.decode([BackupContact].self, from: data)
    }
}

extension ContactBookManager {
    enum MergePolitics {
        case replace, insert
    }

    enum StorageError: Error {
        case cloudUrlNotAvailable
        case localUrlNotAvailable
        case notReady
        case cantParseData
    }
}

extension [Contact] {
    func by(blockchainUid: String?) -> Self {
        guard let blockchainUid else { return self }
        return filter { $0.address(blockchainUid: blockchainUid) != nil }
    }

    func by(address: String, blockchainUid: String) -> Self.Element? {
        filter { $0.address(blockchainUid: blockchainUid)?.address.lowercased() == address.lowercased() }
            .first
    }
}
