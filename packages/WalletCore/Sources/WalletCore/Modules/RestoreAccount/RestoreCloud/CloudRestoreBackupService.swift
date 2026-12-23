import Combine
import Foundation

class CloudRestoreBackupService {
    private let cloudAccountBackupManager = Core.shared.cloudBackupManager
    private let accountManager = Core.shared.accountManager

    private var cancellables = Set<AnyCancellable>()

    private let deleteItemCompletedSubject = PassthroughSubject<Bool, Never>()
    @Published var oneWalletItems = [WalletItem]()
    @Published var fullBackupItems = [AppItem]()
    @Published private(set) var isLoading: Bool

    init() {
        isLoading = cloudAccountBackupManager.isLoading

        cloudAccountBackupManager.$oneWalletItems
            .sink { [weak self] in
                self?.sync(backups: $0)
            }
            .store(in: &cancellables)

        cloudAccountBackupManager.$fullBackupItems
            .sink { [weak self] in
                self?.sync(fullBackupItems: $0)
            }
            .store(in: &cancellables)

        cloudAccountBackupManager.$listStatus
            .sink { [weak self] _ in
                guard let self else { return }
                isLoading = cloudAccountBackupManager.isLoading
            }
            .store(in: &cancellables)

        sync(backups: cloudAccountBackupManager.oneWalletItems)
        sync(fullBackupItems: cloudAccountBackupManager.fullBackupItems)
    }

    private func sync(backups: [String: CloudBackupManager.WalletItem]) {
        let accountUniqueIds = accountManager.accounts.map { $0.type.uniqueId().hs.hex }

        let items = backups.map { filename, item in
            WalletItem(
                filename: filename,
                digest: cloudAccountBackupManager.fileDigests[filename],
                name: item.name,
                backup: item.backup,
                imported: accountUniqueIds.contains(item.backup.id)
            )
        }

        oneWalletItems = items.sorted()
    }

    private func sync(fullBackupItems: [String: FullBackup]) {
        let items = fullBackupItems.map { filename, backup in
            AppItem(filename: filename, digest: cloudAccountBackupManager.fileDigests[filename], name: withoutExtension(filename), backup: backup)
        }

        self.fullBackupItems = items.sorted()
    }

    private func withoutExtension(_ name: String) -> String {
        (name as NSString).deletingPathExtension
    }
}

extension CloudRestoreBackupService {
    func remove(filename: String, digest: Data?) {
        do {
            try cloudAccountBackupManager.delete(filename: filename, digest: digest)
            deleteItemCompletedSubject.send(true)
        } catch {
            deleteItemCompletedSubject.send(false)
        }
    }

    var deleteItemCompletedPublisher: AnyPublisher<Bool, Never> {
        deleteItemCompletedSubject.eraseToAnyPublisher()
    }
}

extension CloudRestoreBackupService {
    class Item: Comparable, Equatable {
        /// The file's actual name in the cloud directory: the item's identity.
        let filename: String
        /// The digest of the file's bytes this item was read from
        let digest: Data?
        let name: String
        var timestamp: TimeInterval? {
            nil
        } // Override in subclasses

        init(filename: String, digest: Data?, name: String) {
            self.filename = filename
            self.digest = digest
            self.name = name
        }

        static func == (lhs: Item, rhs: Item) -> Bool {
            lhs.filename == rhs.filename
        }

        static func < (lhs: Item, rhs: Item) -> Bool {
            if lhs.timestamp == nil, rhs.timestamp == nil {
                return lhs.name < rhs.name
            }
            return (lhs.timestamp ?? 0) < (rhs.timestamp ?? 0)
        }
    }

    class WalletItem: Item {
        let backup: WalletBackup
        let imported: Bool

        init(filename: String, digest: Data?, name: String, backup: WalletBackup, imported: Bool) {
            self.backup = backup
            self.imported = imported
            super.init(filename: filename, digest: digest, name: name)
        }

        override var timestamp: TimeInterval? {
            backup.timestamp
        }
    }

    class AppItem: Item {
        let backup: FullBackup

        init(filename: String, digest: Data?, name: String, backup: FullBackup) {
            self.backup = backup
            super.init(filename: filename, digest: digest, name: name)
        }

        override var timestamp: TimeInterval? {
            backup.timestamp
        }
    }
}
