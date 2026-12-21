import Foundation
import HsToolKit
import KeychainAccess
import Security
import Testing
@testable import WalletCore

/// `KeychainStorage.read` tells "absent" apart from "locked" and from any other failure; the legacy `value(for:)`
/// keeps returning `nil` for all three.
@MainActor
struct KeychainStorageReadTests {
    #if targetEnvironment(simulator)
        @Test func legacyItemProtectionChangesWithoutReplacingData() throws {
            let service = "legacy-item-test-" + UUID().uuidString
            let legacy = Keychain(service: service)
            let key = "synthetic"
            let data = Data("nonsecret fixture".utf8)
            try legacy.set(data, key: key)
            defer { try? legacy.remove(key) }
            let before = try #require(try legacy.get(key) { $0 })
            #expect(before.accessible == kSecAttrAccessibleAfterFirstUnlock as String)
            let storage = KeychainStorage(service: service, logger: Logger(minLogLevel: .error))
            try storage.protectExisting(key, data: data)
            let after = try #require(try legacy.get(key) { $0 })
            #expect(after.accessible == kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly as String)
            #expect(after.data == data)
            #expect(after.persistentRef == before.persistentRef)
        }
    #endif

    @Test func missingItemReadsAsNil() throws {
        let storage = KeychainStorage(backend: FakeKeychainBackend(), logger: Logger(minLogLevel: .error))

        let string: String? = try storage.read(for: "missing")
        let data = try storage.readData(for: "missing")

        #expect(string == nil)
        #expect(data == nil)
        #expect((storage.value(for: "missing") as String?) == nil)
        #expect((storage.value(for: "missing") as Data?) == nil)
    }

    @Test func interactionNotAllowedIsUnavailable() throws {
        let backend = FakeKeychainBackend()
        try backend.set("1234", key: "pin")
        backend.readError = KeychainAccess.Status.interactionNotAllowed
        let storage = KeychainStorage(backend: backend, logger: Logger(minLogLevel: .error))

        #expect(Self.readError(storage: storage, key: "pin")?.isUnavailable == true)
        #expect(Self.readDataError(storage: storage, key: "pin")?.isUnavailable == true)
        #expect((storage.value(for: "pin") as String?) == nil)
        #expect((storage.value(for: "pin") as Data?) == nil)
    }

    @Test func otherStatusIsFailed() throws {
        let backend = FakeKeychainBackend()
        try backend.set("1234", key: "pin")
        backend.readError = KeychainAccess.Status.authFailed
        let storage = KeychainStorage(backend: backend, logger: Logger(minLogLevel: .error))

        let error = Self.readError(storage: storage, key: "pin")
        #expect(error != nil)
        #expect(error?.isUnavailable == false)
        #expect(Self.readDataError(storage: storage, key: "pin")?.isUnavailable == false)
        #expect((storage.value(for: "pin") as String?) == nil)
        #expect((storage.value(for: "pin") as Data?) == nil)
    }

    private static func readError(storage: KeychainStorage, key: String) -> KeychainReadError? {
        do {
            let _: String? = try storage.read(for: key)
            return nil
        } catch {
            return error as? KeychainReadError
        }
    }

    private static func readDataError(storage: KeychainStorage, key: String) -> KeychainReadError? {
        do {
            _ = try storage.readData(for: key)
            return nil
        } catch {
            return error as? KeychainReadError
        }
    }
}

/// In-memory keychain whose reads can be made to fail, for all keys, per key, or for the next few reads of a key;
/// writes can be made to fail too, per key. All state is guarded by `lock`: the code under test may call it from any thread
final class FakeKeychainBackend: IKeychainBackend {
    private let lock = NSLock()
    private var items = [String: Data]()

    private var _readError: Error?
    private var _keyReadErrors = [String: Error]()
    private var _unavailableReads = [String: Int]()
    private var _keyWriteErrors = [String: Error]()
    private var _removeAllError: Error?
    private var _writtenKeys = [String]()
    private var protectedKeys = Set<String>()
    private var _removeAllCount = 0
    private var readCounts = [String: Int]()

    var readError: Error? {
        get { lock.withLock { _readError } }
        set { lock.withLock { _readError = newValue } }
    }

    var keyReadErrors: [String: Error] {
        get { lock.withLock { _keyReadErrors } }
        set { lock.withLock { _keyReadErrors = newValue } }
    }

    /// The next `count` reads of the key fail with `interactionNotAllowed`; later ones go on as configured
    var unavailableReads: [String: Int] {
        get { lock.withLock { _unavailableReads } }
        set { lock.withLock { _unavailableReads = newValue } }
    }

    var keyWriteErrors: [String: Error] {
        get { lock.withLock { _keyWriteErrors } }
        set { lock.withLock { _keyWriteErrors = newValue } }
    }

    var removeAllError: Error? {
        get { lock.withLock { _removeAllError } }
        set { lock.withLock { _removeAllError = newValue } }
    }

    var writtenKeys: [String] {
        lock.withLock { _writtenKeys }
    }

    var removeAllCount: Int {
        lock.withLock { _removeAllCount }
    }

    private func checkRead(_ key: String) throws {
        let error: Error? = lock.withLock {
            readCounts[key, default: 0] += 1

            if let remaining = _unavailableReads[key], remaining > 0 {
                _unavailableReads[key] = remaining - 1
                return KeychainAccess.Status.interactionNotAllowed
            }

            return _keyReadErrors[key] ?? _readError
        }

        if let error {
            throw error
        }
    }

    /// Read attempts of `key`, successful or not
    func readCount(_ key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return readCounts[key] ?? 0
    }

    func getString(_ key: String) throws -> String? {
        try getData(key).flatMap { String(data: $0, encoding: .utf8) }
    }

    func getData(_ key: String) throws -> Data? {
        try checkRead(key)
        lock.lock()
        defer { lock.unlock() }
        return items[key]
    }

    func set(_ value: String, key: String) throws {
        try set(Data(value.utf8), key: key)
    }

    func set(_ value: Data, key: String) throws {
        try lock.withLock {
            if let error = _keyWriteErrors[key] {
                throw error
            }
            items[key] = value
            _writtenKeys.append(key)
        }
    }

    func protectExisting(_ key: String, data: Data) throws {
        try lock.withLock {
            if let error = _keyWriteErrors[key] {
                throw error
            }
            guard items[key] == data else { throw CocoaError(.fileReadCorruptFile) }
            protectedKeys.insert(key)
        }
    }

    func isProtected(_ key: String) -> Bool {
        lock.withLock { protectedKeys.contains(key) }
    }

    func remove(_ key: String) throws {
        lock.withLock {
            items[key] = nil
            _writtenKeys.append(key)
        }
    }

    func removeAll() throws {
        try lock.withLock {
            if let _removeAllError {
                throw _removeAllError
            }
            items = [:]
            _removeAllCount += 1
        }
    }

    func storedString(_ key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return items[key].flatMap { String(data: $0, encoding: .utf8) }
    }

    func clearWrites() {
        lock.withLock { _writtenKeys = [] }
    }
}
