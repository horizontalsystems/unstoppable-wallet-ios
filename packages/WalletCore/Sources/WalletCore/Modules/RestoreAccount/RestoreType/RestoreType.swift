import Foundation

enum RestoreType: String, Identifiable, CaseIterable {
    case passkey
    case recoveryPhrase
    case privateKey
    case backup

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .recoveryPhrase: return "add_wallet.import.recovery_phrase".localized
        case .privateKey: return "add_wallet.import.private_key".localized
        case .passkey: return "add_wallet.import.passkey".localized
        case .backup: return "add_wallet.import.backup".localized
        }
    }

    var description: String {
        switch self {
        case .recoveryPhrase: return "add_wallet.import.recovery_phrase.description".localized
        case .privateKey: return "add_wallet.import.private_key.description".localized
        case .passkey: return "add_wallet.import.passkey.description".localized
        case .backup: return "add_wallet.import.backup.description".localized
        }
    }

    var icon: String {
        switch self {
        case .recoveryPhrase: return "pen"
        case .privateKey: return "key"
        case .passkey: return "face_id"
        case .backup: return "cloud"
        }
    }

    var accessibilityIdentifier: String {
        switch self {
        case .recoveryPhrase: return TestTags.importRecoveryPhrase
        case .privateKey: return TestTags.importPrivateKey
        case .passkey: return TestTags.importPasskey
        case .backup: return TestTags.importBackupFile
        }
    }
}
