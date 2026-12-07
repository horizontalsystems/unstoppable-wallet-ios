import HdWalletKit

public class Account: Identifiable {
    public let id: String
    var level: Int
    public var name: String
    public let type: AccountType
    public let origin: AccountOrigin
    var backedUp: Bool
    var fileBackedUp: Bool

    public init(id: String, level: Int, name: String, type: AccountType, origin: AccountOrigin, backedUp: Bool, fileBackedUp: Bool) {
        self.id = id
        self.level = level
        self.name = name
        self.type = type
        self.origin = origin
        self.backedUp = backedUp
        self.fileBackedUp = fileBackedUp
    }

    public var watchAccount: Bool {
        switch type {
        case .evmAddress, .tronAddress, .tonAddress, .solanaAddress, .stellarAccount, .xrpAddress, .nearAddress, .thorChainAddress, .mayaChainAddress, .btcAddress, .moneroWatchAccount, .zcashViewingKey:
            return true
        case .passkeyOwned:
            return false
        case let .hdExtendedKey(key):
            switch key {
            case .public: return true
            default: return false
            }
        default:
            return false
        }
    }

    var nonStandard: Bool {
        guard case let .mnemonic(_, _, bip39Compliant) = type else {
            return false
        }

        return !bip39Compliant
    }

    var nonRecommended: Bool {
        guard case let .mnemonic(words, salt, bip39Compliant) = type, bip39Compliant else {
            return false
        }

        return !(Mnemonic.language(words: words) == Mnemonic.Language.english && PassphraseValidator.validate(text: salt))
    }

    var canBeBackedUp: Bool {
        switch type {
        case .mnemonic: return true
        default: return false
        }
    }
}

extension Account: Hashable {
    public static func == (lhs: Account, rhs: Account) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

public enum AccountOrigin: String {
    case created
    case restored
}
