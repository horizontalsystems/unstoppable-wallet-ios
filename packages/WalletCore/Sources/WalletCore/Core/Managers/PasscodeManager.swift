import Combine
import HsExtensions

public class PasscodeManager {
    private let separator = "|"
    private let passcodeKey = "pin_keychain_key"

    private let biometryManager: BiometryManager
    private let keychainStorage: KeychainStorage

    private var passcodes = [String]()

    @DistinctPublished private(set) var currentPasscodeLevel: Int
    @DistinctPublished private(set) var isPasscodeSet = false
    @DistinctPublished private(set) var isDuressPasscodeSet = false

    /// The stored PIN could not be read (any keychain error other than "not found"). The app must not be shown
    /// without it, and nothing may overwrite it, until a reload succeeds
    @DistinctPublished private(set) var isPasscodeUnreadable = false
    /// The last failed read was `KeychainReadError.unavailable` (device locked), worth waiting for
    private(set) var isPasscodeUnavailable = false

    /// Runs before a first PIN is saved (no PIN set before). Throwing stops the PIN from being saved.
    /// Wired in `Core` to reset unreadable lockout counters, which have no PIN to protect at that point
    var willSetFirstPasscode: (() throws -> Void)?

    public init(biometryManager: BiometryManager, keychainStorage: KeychainStorage) {
        self.biometryManager = biometryManager
        self.keychainStorage = keychainStorage

        var readError: Error?

        do {
            passcodes = try Self.passcodes(raw: keychainStorage.read(for: passcodeKey), separator: separator)
        } catch {
            readError = error
            passcodes = [""]
        }

        currentPasscodeLevel = passcodes.count - 1

        if let readError {
            isPasscodeUnreadable = true
            isPasscodeUnavailable = (readError as? KeychainReadError)?.isUnavailable ?? false
        }

        syncState()
    }

    private static func passcodes(raw: String?, separator: String) -> [String] {
        if let raw, !raw.isEmpty {
            return raw.components(separatedBy: separator)
        }

        return [""]
    }

    private func syncState() {
        isPasscodeSet = passcodes.last.map { !$0.isEmpty } ?? false
        isDuressPasscodeSet = passcodes.count > currentPasscodeLevel + 1

        syncBiometry()
    }

    private func syncBiometry() {
        // an unreadable PIN is not a removed PIN: keep the user's biometry setting
        if !isPasscodeUnreadable, !isPasscodeSet, biometryManager.biometryEnabledType.isEnabled {
            biometryManager.biometryEnabledType = .off
        }
    }

    /// Reads the PIN and applies it. The unreadable flag is cleared last: every subscriber that reacts to the new level
    /// or `isPasscodeSet` still sees the PIN as unreadable (accounts stay hidden, the app stays closed, duress accounts
    /// are not moved) until the whole state is in place, and `syncState()` writes nothing back while it is set.
    /// Only then the biometry switch-off check runs, on a PIN that was really read
    @discardableResult
    private func reload() -> Bool {
        do {
            let raw: String? = try keychainStorage.read(for: passcodeKey)

            passcodes = Self.passcodes(raw: raw, separator: separator)
            currentPasscodeLevel = passcodes.count - 1
            syncState()

            isPasscodeUnavailable = false
            isPasscodeUnreadable = false
            syncBiometry()

            return true
        } catch {
            isPasscodeUnavailable = (error as? KeychainReadError)?.isUnavailable ?? false

            if !isPasscodeUnreadable {
                // a forced re-read failed: drop the PIN held in memory, as `init` does for an unreadable PIN
                isPasscodeUnreadable = true
                passcodes = [""]
                currentPasscodeLevel = passcodes.count - 1
                syncState()
            }

            return false
        }
    }

    private func ensureReadable() throws {
        if isPasscodeUnreadable {
            throw PasscodeError.unreadable
        }
    }

    private func save(passcodes: [String]) throws {
        try keychainStorage.set(value: passcodes.joined(separator: separator), for: passcodeKey)
    }
}

extension PasscodeManager {
    /// Re-reads the PIN while it is unreadable. Returns whether the PIN is now known
    @discardableResult
    func reloadIfNeeded() -> Bool {
        guard isPasscodeUnreadable else {
            return true
        }

        return reload()
    }

    /// Re-reads the PIN even though it was read: the first-launch keychain wipe ran after `init` had read
    /// the previous install's PIN
    func reloadAfterKeychainClear() {
        reload()
    }

    func isValid(passcode: String) -> Bool {
        passcodes[currentPasscodeLevel] == passcode
    }

    func isValid(duressPasscode: String) -> Bool {
        let duressLevel = currentPasscodeLevel + 1

        guard passcodes.count > duressLevel else {
            return false
        }

        return passcodes[duressLevel] == duressPasscode
    }

    func has(passcode: String) -> Bool {
        passcodes.contains(passcode)
    }

    func setLastPasscode() {
        guard !passcodes.isEmpty else {
            return
        }

        let level = passcodes.count - 1

        guard currentPasscodeLevel != level else {
            return
        }

        currentPasscodeLevel = level
        syncState()
    }

    func set(currentPasscode: String) {
        guard let level = passcodes.firstIndex(of: currentPasscode), currentPasscodeLevel != level else {
            return
        }

        currentPasscodeLevel = level
        syncState()
    }

    func set(passcode: String) throws {
        try ensureReadable()

        if !isPasscodeSet {
            try willSetFirstPasscode?()
        }

        var newPasscodes = passcodes

        newPasscodes[currentPasscodeLevel] = passcode

        try save(passcodes: newPasscodes)
        passcodes = newPasscodes
        syncState()
    }

    func removePasscode() throws {
        try ensureReadable()

        var newPasscodes = passcodes

        newPasscodes[currentPasscodeLevel] = ""
        newPasscodes = Array(newPasscodes.prefix(currentPasscodeLevel + 1))

        try save(passcodes: newPasscodes)
        passcodes = newPasscodes
        syncState()
    }

    func set(duressPasscode: String) throws {
        try ensureReadable()

        var newPasscodes = passcodes

        if newPasscodes.count > currentPasscodeLevel + 1 {
            newPasscodes[currentPasscodeLevel + 1] = duressPasscode
        } else {
            newPasscodes.append(duressPasscode)
        }

        try save(passcodes: newPasscodes)
        passcodes = newPasscodes
        syncState()
    }

    func removeDuressPasscode() throws {
        try ensureReadable()

        var newPasscodes = passcodes

        newPasscodes = Array(newPasscodes.prefix(currentPasscodeLevel + 1))

        try save(passcodes: newPasscodes)
        passcodes = newPasscodes
        syncState()
    }
}

extension PasscodeManager {
    enum PasscodeError: Error {
        case unreadable
    }
}
