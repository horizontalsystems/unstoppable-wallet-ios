import Foundation

/// Encrypts and decrypts the secrets of a settings backup section with the backup's passphrase, as the full backup
/// encrypts its accounts. The app creates one for each backup or restore step that passes it to the plugins and drops
/// its passphrase when that step returns; from then on `encrypt` and `decrypt` throw `CryptoError.invalidated`.
public final class BackupSectionCrypto {
    private let lock = NSLock()
    private var passphrase: String?

    init(passphrase: String) {
        self.passphrase = passphrase
    }

    public func encrypt(data: Data) throws -> BackupCrypto {
        try BackupCrypto.encrypt(data: data, passphrase: validPassphrase())
    }

    public func decrypt(crypto: BackupCrypto) throws -> Data {
        try crypto.decrypt(passphrase: validPassphrase())
    }

    /// Drops the passphrase; later `encrypt` and `decrypt` calls throw `CryptoError.invalidated`.
    func invalidate() {
        lock.withLock { passphrase = nil }
    }

    private func validPassphrase() throws -> String {
        guard let passphrase = lock.withLock({ passphrase }) else {
            throw CryptoError.invalidated
        }

        return passphrase
    }
}

public extension BackupSectionCrypto {
    enum CryptoError: Error {
        /// The step the object was created for has returned and its passphrase is dropped.
        case invalidated
    }
}

/// Logging, interpolation and `dump` print a fixed text and no children, never the passphrase.
extension BackupSectionCrypto: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "BackupSectionCrypto(redacted)"
    }

    public var debugDescription: String {
        "BackupSectionCrypto(redacted)"
    }

    public var customMirror: Mirror {
        Mirror(self, children: [])
    }
}

/// Supplies the plugin's section of the full backup's settings: its node selection and custom nodes, as JSON under
/// its own key. Android and other app versions read and write the same JSON, so a section keeps its key and shape.
///
/// A section has two forms: the file form, written in the backup file, and the plain form, which the app holds between
/// reading the file and restoring it (secrets decrypted). A chain with no secrets in its section uses one form for both.
/// Every member is called on the thread of the backup or restore flow that calls it.
public protocol SettingsBackupCapability: BlockchainPlugin {
    /// The section's key in the settings JSON. A constant.
    var settingsBackupKey: String { get }
    /// The section in its plain form: the current selection and custom nodes when `includeCustomNodes`, otherwise
    /// the empty section the file still carries.
    func settingsBackupSection(includeCustomNodes: Bool) throws -> Data
    /// The plain section in its file form, secrets encrypted with `crypto`.
    func encryptSettingsBackupSection(_ section: Data, crypto: BackupSectionCrypto) throws -> Data
    /// The file section in its plain form; `section` is nil when the file has none or it does not decode, which reads
    /// as the empty section. Throws when a secret does not decrypt with `crypto`.
    func decryptSettingsBackupSection(_ section: Data?, crypto: BackupSectionCrypto) throws -> Data
    /// Applies a plain section.
    func restoreSettingsBackupSection(_ section: Data)
    /// The number of custom nodes the backup screen counts: those on the device now.
    var customNodeCount: Int { get }
    /// The number of custom nodes in a plain section, which the restore screen counts.
    func customNodeCount(section: Data) -> Int
}
