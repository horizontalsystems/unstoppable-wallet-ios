import Foundation
import Testing
@testable import WalletCore

/// A backup file's actual name is its identity: every file in the directory reserves its name, a save never replaces a file,
/// and a delete removes only the file the item was read from.
final class CloudBackupManagerTests {
    private let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("CloudBackupManagerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: name reservation

    @Test func undecodableFileReservesItsName() throws {
        try write("not a backup", to: "My Wallet.json")
        try write("", to: ".Other.json.icloud")
        try write("", to: "notes.txt")

        let manager = makeManager()

        #expect(manager.oneWalletItems.isEmpty)
        #expect(manager.fullBackupItems.isEmpty)
        #expect(Set(manager.existFilenames) == ["My Wallet", "Other"])
        let filenames = try contents()
        #expect(CloudBackupManager.isReserved(name: "my wallet", filenames: filenames))
        #expect(CloudBackupManager.isReserved(name: "OTHER", filenames: filenames))
        #expect(!CloudBackupManager.isReserved(name: "notes", filenames: filenames))
    }

    // MARK: name check before the password is saved

    @Test func nameTakenAfterTheListWasLoadedIsNotFree() throws {
        let manager = makeManager()
        try write("original", to: "Wallet.json")
        #expect(manager.existFilenames.isEmpty)

        #expect(throws: BackupFilenameValidator.ValidationError.alreadyExists) {
            try manager.checkNameIsFree("wallet")
        }
    }

    @Test func nameOfANotYetDownloadedFileIsNotFree() throws {
        let manager = makeManager()
        try write("", to: ".Wallet.json.icloud")

        #expect(throws: BackupFilenameValidator.ValidationError.alreadyExists) {
            try manager.checkNameIsFree("Wallet")
        }
    }

    @Test func unusedNameIsFree() throws {
        try write("original", to: "Wallet.json")

        try makeManager().checkNameIsFree("Wallet 2")
    }

    @Test func everyNameIsFreeWhenTheFolderIsMissing() throws {
        let manager = makeManager()
        try FileManager.default.removeItem(at: directory)

        try manager.checkNameIsFree("Wallet")
    }

    // MARK: write

    @Test func writeIsRefusedAtCommitWhenTheNameIsTaken() throws {
        let manager = makeManager()
        #expect(manager.existFilenames.isEmpty)

        // appears after the manager last read the directory, and does not decode
        try write("original", to: "Wallet.json")

        #expect(throws: BackupFilenameValidator.ValidationError.alreadyExists) {
            try manager.save(encoded: Data("replacement".utf8), name: "wallet")
        }
        #expect(throws: BackupFilenameValidator.ValidationError.alreadyExists) {
            try manager.save(encoded: Data("replacement".utf8), name: "Wallet")
        }

        #expect(try read("Wallet.json") == "original")
        #expect(try contents() == ["Wallet.json"])
    }

    @Test func writeNeverReplacesAnExistingFile() throws {
        try write("original", to: "Wallet.json")

        #expect(throws: FileStorage.StorageError.fileExists) {
            try FileStorage().writeNew(directoryUrl: directory, filename: "Wallet.json", data: Data("replacement".utf8)) { _ in false }
        }

        #expect(try read("Wallet.json") == "original")
    }

    @Test func writeOfAFreeNameSucceeds() throws {
        try write("original", to: "Wallet.json")
        let manager = makeManager()

        try manager.save(encoded: Data("new".utf8), name: "Wallet 2")

        #expect(try read("Wallet 2.json") == "new")
        #expect(try read("Wallet.json") == "original")
    }

    // MARK: delete

    @Test func storedNameOfAV2FileDoesNotSelectAnotherFile() throws {
        try write(Self.walletBackup(id: "aa"), to: "Victim.json")
        try write(#"{"name":"Victim.json","backup":\#(Self.walletBackup(id: "bb"))}"#, to: "Other.json")

        let manager = makeManager()

        try manager.delete(uniqueId: "bb")

        #expect(try contents() == ["Victim.json"])
        #expect(try read("Victim.json") == Self.walletBackup(id: "aa"))
    }

    @Test func storedNameOfAV2FileDoesNotHideAnotherBackup() throws {
        try write(Self.walletBackup(id: "aa"), to: "Victim.json")
        try write(#"{"name":"Victim.json","backup":\#(Self.walletBackup(id: "bb"))}"#, to: "Other.json")

        let manager = makeManager()

        #expect(Set(manager.oneWalletItems.keys) == ["Victim.json", "Other.json"])
        #expect(manager.oneWalletItems["Victim.json"]?.backup.id == "aa")
        #expect(manager.oneWalletItems["Victim.json"]?.name == "Victim")
        #expect(manager.oneWalletItems["Other.json"]?.backup.id == "bb")
        #expect(manager.oneWalletItems["Other.json"]?.name == "Victim.json")
        #expect(manager.backedUp(uniqueId: Data([0xAA])))
        #expect(manager.backedUp(uniqueId: Data([0xBB])))
    }

    @Test func deleteOfAFullBackupRemovesOnlyThatFile() throws {
        try makeManager().save(accountIds: [], passphrase: "Full-Backup-Passphrase-1", name: "Full")
        let fullBackupId = try #require(makeManager().fullBackupItems["Full.json"]?.id)

        // a wallet backup that shares the full backup's ID
        try write(Self.walletBackup(id: fullBackupId), to: "Wallet.json")
        let manager = makeManager()
        #expect(manager.oneWalletItems["Wallet.json"]?.backup.id == fullBackupId)

        try manager.delete(filename: "Full.json")

        #expect(try contents() == ["Wallet.json"])
        #expect(manager.fullBackupItems.isEmpty)
        #expect(Set(manager.oneWalletItems.keys) == ["Wallet.json"])
    }

    @Test func deleteByFilenameRemovesOnlyThatFile() throws {
        try write(Self.walletBackup(id: "aa"), to: "Victim.json")
        try write(#"{"name":"Victim.json","backup":\#(Self.walletBackup(id: "bb"))}"#, to: "Other.json")

        let manager = makeManager()

        #expect(throws: CloudBackupManager.BackupError.itemNotFound) {
            try manager.delete(filename: "Victim")
        }
        try manager.delete(filename: "Other.json")

        #expect(try contents() == ["Victim.json"])
    }

    @Test func deleteByAccountIsRefusedWhenTwoFilesHoldIt() throws {
        try write(Self.walletBackup(id: "aa"), to: "First.json")
        try write(#"{"name":"Second","backup":\#(Self.walletBackup(id: "aa"))}"#, to: "Second.json")

        let manager = makeManager()

        #expect(throws: CloudBackupManager.BackupError.ambiguousItem) {
            try manager.delete(uniqueId: "aa")
        }

        #expect(try contents() == ["First.json", "Second.json"])
    }

    @Test func deleteFreesTheName() throws {
        try write(Self.walletBackup(id: "aa"), to: "Wallet.json")
        let manager = makeManager()
        #expect(manager.existFilenames == ["Wallet"])

        try manager.delete(filename: "Wallet.json")

        #expect(try contents().isEmpty)
        #expect(manager.existFilenames.isEmpty)
    }

    @Test func deleteIsRefusedWhenTheFileChangedSinceItWasListed() throws {
        try write(Self.walletBackup(id: "aa", timestamp: 1), to: "Wallet.json")
        let manager = makeManager()

        // another device replaced the backup at the same name before the list refreshed
        try write(Self.walletBackup(id: "aa", timestamp: 2), to: "Wallet.json")

        #expect(throws: FileStorage.StorageError.fileChanged) {
            try manager.delete(filename: "Wallet.json")
        }

        #expect(try read("Wallet.json") == Self.walletBackup(id: "aa", timestamp: 2))
        #expect(manager.oneWalletItems["Wallet.json"] != nil)
    }

    @Test func deleteIsRefusedWhenTheFileCannotBeRead() throws {
        try write(Self.walletBackup(id: "aa"), to: "Wallet.json")
        let manager = makeManager()

        try FileManager.default.removeItem(at: directory.appendingPathComponent("Wallet.json"))
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Wallet.json"), withIntermediateDirectories: false)

        #expect(throws: (any Error).self) {
            try manager.delete(filename: "Wallet.json")
        }

        #expect(try contents() == ["Wallet.json"])
        #expect(manager.oneWalletItems["Wallet.json"] != nil)
    }

    @Test func deleteWithTheRowsDigestIsRefusedAfterAReload() throws {
        try write(Self.walletBackup(id: "aa", timestamp: 1), to: "Wallet.json")
        let shown = try #require(makeManager().fileDigests["Wallet.json"])

        // the file is replaced and the list reloads while the row's delete menu is open
        try write(Self.walletBackup(id: "aa", timestamp: 2), to: "Wallet.json")
        let reloaded = makeManager()

        #expect(throws: FileStorage.StorageError.fileChanged) {
            try reloaded.delete(filename: "Wallet.json", digest: shown)
        }

        #expect(try read("Wallet.json") == Self.walletBackup(id: "aa", timestamp: 2))
    }

    @Test func deleteOfAFileAlreadyGoneSucceeds() throws {
        try write(Self.walletBackup(id: "aa"), to: "Wallet.json")
        let manager = makeManager()

        try FileManager.default.removeItem(at: directory.appendingPathComponent("Wallet.json"))

        try manager.delete(filename: "Wallet.json")

        #expect(manager.oneWalletItems.isEmpty)
        #expect(manager.existFilenames.isEmpty)
    }

    @Test func deleteByAccountIsRefusedForAFileThatIsAlsoAFullBackup() throws {
        try write(combinedBackup(walletId: "aa"), to: "Combined.json")
        let manager = makeManager()
        #expect(manager.oneWalletItems["Combined.json"]?.backup.id == "aa")

        #expect(throws: CloudBackupManager.BackupError.containsFullBackup) {
            try manager.delete(uniqueId: "aa")
        }

        #expect(try contents() == ["Combined.json"])
    }

    // MARK: format

    @Test func fileThatDecodesAsWalletAndFullBackupIsListedOnce() throws {
        try makeManager().save(accountIds: [], passphrase: "Full-Backup-Passphrase-1", name: "Full")
        let combined = try combinedBackup(walletId: "aa")
        #expect((try? JSONDecoder().decode(FullBackup.self, from: Data(combined.utf8))) != nil)
        #expect((try? JSONDecoder().decode(CloudRestoreBackupListModule.RestoredBackup.self, from: Data(combined.utf8))) != nil)
        try write(combined, to: "Combined.json")

        let manager = makeManager()

        #expect(manager.oneWalletItems["Combined.json"]?.backup.id == "aa")
        #expect(manager.fullBackupItems["Combined.json"] == nil)
        #expect(manager.fullBackupItems["Full.json"] != nil)
    }

    // MARK: background loading

    @Test(.timeLimit(.minutes(1))) func backgroundLoadAppliesItemsBeforeSuccess() async throws {
        try write(Self.walletBackup(id: "aa"), to: "Wallet.json")
        let manager = makeManager(loadsOnBackgroundQueue: true)

        try await waitForListStatus(.known, manager: manager)

        await MainActor.run {
            guard case .success = manager.state else {
                Issue.record("expected success, got \(manager.state)")
                return
            }
            #expect(manager.oneWalletItems["Wallet.json"]?.backup.id == "aa")
            #expect(manager.backedUp(uniqueId: Data([0xAA])))
            #expect(manager.existFilenames == ["Wallet"])
        }
    }

    /// The backup prompt is held back while the status is `.pending`: a stuck iCloud must not silence it for good
    @Test(.timeLimit(.minutes(1))) func stuckFirstLoadBecomesUnknownAndALateResultIsApplied() async throws {
        try write(Self.walletBackup(id: "aa"), to: "Wallet.json")
        let iCloudAnswers = DispatchSemaphore(value: 0)
        defer { iCloudAnswers.signal() }
        let manager = CloudBackupManager(
            directoryUrl: { [directory] in
                iCloudAnswers.wait()
                iCloudAnswers.signal()
                return directory
            },
            appBackupProvider: Core.shared.appBackupProvider,
            logger: nil,
            monitorChanges: false,
            downloadsUbiquitousItems: false,
            loadsOnBackgroundQueue: true,
            firstLoadTimeout: 0.05
        )

        try await waitForListStatus(.unknown, manager: manager)
        await MainActor.run { #expect(manager.oneWalletItems.isEmpty) }

        iCloudAnswers.signal()
        try await waitForListStatus(.known, manager: manager)
        await MainActor.run { #expect(manager.backedUp(uniqueId: Data([0xAA]))) }
    }

    // MARK: helpers

    /// Read on main, where the manager writes
    private func waitForListStatus(_ status: CloudBackupManager.ListStatus, manager: CloudBackupManager) async throws {
        let deadline = Date().addingTimeInterval(10)
        while await MainActor.run(body: { manager.listStatus != status }), Date() < deadline {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        await MainActor.run { #expect(manager.listStatus == status) }
    }

    /// A full backup that also carries the fields of a V2 wallet backup
    private func combinedBackup(walletId: String) throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CloudBackupManagerTests-full-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let manager = CloudBackupManager(directoryUrl: { directory }, appBackupProvider: Core.shared.appBackupProvider, logger: nil, monitorChanges: false, downloadsUbiquitousItems: false)
        try manager.save(accountIds: [], passphrase: "Full-Backup-Passphrase-1", name: "Full")
        let full = try String(decoding: Data(contentsOf: directory.appendingPathComponent("Full.json")), as: UTF8.self)
        #expect(full.hasPrefix("{"))

        return #"{"name":"Combined","backup":\#(Self.walletBackup(id: walletId)),"# + full.dropFirst()
    }

    /// The directory is not in iCloud, and asking iCloud for its files can block forever on a freshly booted simulator
    private func makeManager(loadsOnBackgroundQueue: Bool = false) -> CloudBackupManager {
        CloudBackupManager(
            directoryUrl: { [directory] in directory },
            appBackupProvider: Core.shared.appBackupProvider,
            logger: nil,
            monitorChanges: false,
            downloadsUbiquitousItems: false,
            loadsOnBackgroundQueue: loadsOnBackgroundQueue
        )
    }

    private func write(_ string: String, to filename: String) throws {
        try Data(string.utf8).write(to: directory.appendingPathComponent(filename))
    }

    private func read(_ filename: String) throws -> String {
        try String(decoding: Data(contentsOf: directory.appendingPathComponent(filename)), as: UTF8.self)
    }

    private func contents() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    private static func walletBackup(id: String, timestamp: Int = 1) -> String {
        """
        {"crypto":{"cipher":"aes-128-ctr","cipherparams":{"iv":"00"},"ciphertext":"AA==","kdf":"scrypt",\
        "kdfparams":{"dklen":32,"n":16384,"p":4,"r":8,"salt":"00"},"mac":"00"},\
        "enabled_wallets":[],"id":"\(id)","type":"mnemonic","manual_backup":false,"file_backup":false,"version":2,"timestamp":\(timestamp)}
        """
    }
}
