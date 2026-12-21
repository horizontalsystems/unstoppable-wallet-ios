import Foundation
import HsToolKit
import KeychainAccess
import Security

public enum KeychainReadError: Error {
    case unavailable(underlying: Error) // errSecInteractionNotAllowed (-25308): device locked
    case failed(underlying: Error) // any other OSStatus or conversion error

    public var isUnavailable: Bool {
        if case .unavailable = self {
            return true
        }

        return false
    }

    public var underlying: Error {
        switch self {
        case let .unavailable(error): return error
        case let .failed(error): return error
        }
    }
}

protocol IKeychainBackend {
    func getString(_ key: String) throws -> String?
    func getData(_ key: String) throws -> Data?
    func set(_ value: String, key: String) throws
    func set(_ value: Data, key: String) throws
    func protectExisting(_ key: String, data: Data) throws
    func remove(_ key: String) throws
    func removeAll() throws
}

/// KeychainAccess declares these methods with a defaulted `ignoringAttributeSynchronizable` argument,
/// which does not satisfy the protocol requirements directly
struct KeychainAccessBackend: IKeychainBackend {
    let keychain: Keychain

    func getString(_ key: String) throws -> String? {
        try keychain.getString(key, ignoringAttributeSynchronizable: true)
    }

    func getData(_ key: String) throws -> Data? {
        try keychain.getData(key, ignoringAttributeSynchronizable: true)
    }

    func set(_ value: String, key: String) throws {
        try keychain.set(value, key: key, ignoringAttributeSynchronizable: true)
    }

    func set(_ value: Data, key: String) throws {
        try keychain.set(value, key: key, ignoringAttributeSynchronizable: true)
    }

    func protectExisting(_ key: String, data: Data) throws {
        let item = try keychain.get(key, ignoringAttributeSynchronizable: false) { $0 }
        guard let item, item.data == data else { throw CocoaError(.fileReadCorruptFile) }
        if item.accessible == kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly as String {
            return
        }

        // KeychainAccess.set also replaces the data. Update only the protection
        // of the exact local item that was checked, without removing it.
        guard let reference = item.persistentRef else { throw CocoaError(.fileReadUnknown) }
        let query = [kSecValuePersistentRef as String: reference]
        let attributes = [kSecAttrAccessible as String: kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    func remove(_ key: String) throws {
        try keychain.remove(key, ignoringAttributeSynchronizable: true)
    }

    func removeAll() throws {
        try keychain.removeAll()
    }
}

public class KeychainStorage {
    private let keychain: IKeychainBackend
    private let logger: Logger

    private let diagnosticLock = NSLock()
    private var didLogUnavailable = false

    public init(service: String, logger: Logger) {
        keychain = KeychainAccessBackend(keychain: Keychain(service: service).accessibility(.whenPasscodeSetThisDeviceOnly))
        self.logger = logger
    }

    init(backend: IKeychainBackend, logger: Logger) {
        keychain = backend
        self.logger = logger
    }

    /// KeychainAccess reports every OSStatus as `KeychainAccess.Status`, so no other error type can mean "device locked"
    static func classify(error: Error) -> KeychainReadError {
        if let error = error as? KeychainReadError {
            return error
        }

        if let status = error as? KeychainAccess.Status, status == .interactionNotAllowed {
            return .unavailable(underlying: error)
        }

        return .failed(underlying: error)
    }

    func protectExisting(_ key: String, data: Data) throws {
        try keychain.protectExisting(key, data: data)
    }

    private func handleRead(error: Error, key: String) -> KeychainReadError {
        let readError = Self.classify(error: error)

        logger.log(level: .error, message: "Keychain 'GET' for \(key) failed due to: \(String(reflecting: readError.underlying))", context: ["Keychain"], save: true)

        if readError.isUnavailable {
            logFirstUnavailable()
        }

        return readError
    }

    private func logFirstUnavailable() {
        diagnosticLock.lock()
        let shouldLog = !didLogUnavailable
        didLogUnavailable = true
        diagnosticLock.unlock()

        guard shouldLog else {
            return
        }

        let processInfo = ProcessInfo.processInfo
        let prewarm = processInfo.environment["ActivePrewarm"] ?? "nil"
        let uptime = String(format: "%.1f", processInfo.systemUptime)
        let sinceStart = String(format: "%.1f", ProcessClock.secondsSinceStart)

        logger.log(level: .error, message: "Keychain unavailable (device locked): ActivePrewarm=\(prewarm), systemUptime=\(uptime)s, sinceProcessStart=\(sinceStart)s", context: ["Keychain"], save: true)
    }
}

public extension KeychainStorage {
    /// Returns `nil` only when the item does not exist. Throws `KeychainReadError.unavailable` while the device is locked,
    /// and `KeychainReadError.failed` for any other failure, including a value that cannot be converted to `T`
    func read<T: LosslessStringConvertible>(for key: String) throws -> T? {
        do {
            guard let string = try keychain.getString(key) else {
                return nil
            }

            guard let value = T(string) else {
                throw KeychainReadError.failed(underlying: KeychainAccess.Status.conversionError)
            }

            return value
        } catch {
            throw handleRead(error: error, key: key)
        }
    }

    /// Returns `nil` only when the item does not exist; see `read(for:)`
    func readData(for key: String) throws -> Data? {
        do {
            return try keychain.getData(key)
        } catch {
            throw handleRead(error: error, key: key)
        }
    }

    func value<T: LosslessStringConvertible>(for key: String) -> T? {
        try? read(for: key)
    }

    func set(value: (some LosslessStringConvertible)?, for key: String) throws {
        do {
            if let value {
                try keychain.set(value.description, key: key)
            } else {
                try keychain.remove(key)
            }
        } catch {
            logger.log(level: .error, message: "Keychain 'SET' for \(key) failed due to: \(String(reflecting: error))", context: ["Keychain"], save: true)
            throw error
        }
    }

    func value(for key: String) -> Data? {
        try? readData(for: key)
    }

    func set(value: Data?, for key: String) throws {
        do {
            if let value {
                try keychain.set(value, key: key)
            } else {
                try keychain.remove(key)
            }
        } catch {
            logger.log(level: .error, message: "Keychain 'SET' for \(key) failed due to: \(String(reflecting: error))", context: ["Keychain"], save: true)
            throw error
        }
    }

    func removeValue(for key: String) throws {
        do {
            try keychain.remove(key)
        } catch {
            logger.log(level: .error, message: "Keychain 'REMOVE' for \(key) failed due to: \(String(reflecting: error))", context: ["Keychain"], save: true)
            throw error
        }
    }

    func clear() throws {
        do {
            try keychain.removeAll()
        } catch {
            logger.log(level: .error, message: "Keychain 'CLEAR' failed due to: \(String(reflecting: error))", context: ["Keychain"], save: true)
            throw error
        }
    }
}
