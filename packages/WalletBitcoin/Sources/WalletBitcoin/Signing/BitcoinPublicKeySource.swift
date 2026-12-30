@preconcurrency import BitcoinCore
import Foundation
import HdWalletKit
import WalletCore

/// Supplies a kit with the public keys of the HD accounts, from the stored ones. A key that is not stored yet is read in the
/// background, and the kit is told when it is there. The kit retains the source.
///
/// `@unchecked Sendable`: all mutable state is behind `lock`.
final class BitcoinPublicKeySource: IHDPublicKeySource, @unchecked Sendable {
    private static let accountDepth: UInt8 = 3

    private let keys: BitcoinAccountKeys
    private let stored: @Sendable (KeyRef) -> HDPublicKey?
    private let load: @Sendable (KeyRef) async -> HDPublicKey?

    private let lock = NSLock()
    private var publicKeys = [Int: HDPublicKey]()
    /// The accounts whose key is being loaded.
    private var loading = Set<Int>()
    /// The accounts whose key the kit asked for and was not told about yet. A failed load leaves its account here, so that a
    /// later one, also a look-ahead, tells the kit.
    private var awaited = Set<Int>()
    private var onUpdated: (@Sendable () -> Void)?
    /// A key the kit waits for came before the kit was attached: while its initializer ran.
    private var hasMissedUpdate = false

    /// `stored` looks a key up and must not read the secret; `load` reads and stores a missing one.
    init(keys: BitcoinAccountKeys, stored: @escaping @Sendable (KeyRef) -> HDPublicKey?, load: @escaping @Sendable (KeyRef) async -> HDPublicKey?) {
        self.keys = keys
        self.stored = stored
        self.load = load
    }

    /// Held weakly: `kitLifecycle` retains the kit, which retains the source.
    func attach(kitLifecycle: BitcoinKitLifecycle) {
        attach { [weak kitLifecycle] in kitLifecycle?.publicKeysUpdated() }
    }

    /// `onUpdated` is called on a background thread, never from inside a call of the kit.
    func attach(onUpdated: @escaping @Sendable () -> Void) {
        let hasMissedUpdate = lock.withLock {
            self.onUpdated = onUpdated
            defer { self.hasMissedUpdate = false }
            return self.hasMissedUpdate
        }

        if hasMissedUpdate {
            Task { onUpdated() }
        }
    }

    /// The kit asks on each derivation, also while it holds its own locks. A known key also starts the load of the next
    /// account's: the kit scans no block again for a key that comes late, and it asks for an account before the next one is needed.
    func accountPublicKey(account: Int) -> HDPublicKey? {
        guard let publicKey = knownPublicKey(account: account) else {
            return nil
        }

        startLoading(account: account + 1, isAwaited: false)

        return publicKey
    }

    func requestAccountPublicKey(account: Int) {
        startLoading(account: account, isAwaited: true)
    }

    private func knownPublicKey(account: Int) -> HDPublicKey? {
        if let publicKey = lock.withLock({ publicKeys[account] }) {
            return publicKey
        }

        guard let publicKey = stored(keys.accountKey(account: UInt32(account))), publicKey.depth == Self.accountDepth else {
            return nil
        }

        lock.withLock { publicKeys[account] = publicKey }
        return publicKey
    }

    /// One load per account at a time. A failed look-ahead is tried again on the next `accountPublicKey` call, as often as the
    /// cooldown behind `load` allows. A failed load the kit requested is tried again when the kit asks again, or by the look-ahead
    /// of the account before it.
    private func startLoading(account: Int, isAwaited: Bool) {
        let isStarted = lock.withLock {
            // a look-ahead has nothing to do for a known key; the kit may ask for one that came just after it missed it
            if !isAwaited, publicKeys[account] != nil {
                return false
            }

            if isAwaited {
                awaited.insert(account)
            }

            return loading.insert(account).inserted
        }

        guard isStarted else {
            return
        }

        Task { [self] in
            let publicKey = await load(keys.accountKey(account: UInt32(account)))
            finishLoading(account: account, publicKey: publicKey)?()
        }
    }

    /// Returns what tells the kit, when it waits for the key.
    private func finishLoading(account: Int, publicKey: HDPublicKey?) -> (@Sendable () -> Void)? {
        lock.withLock {
            loading.remove(account)

            guard let publicKey, publicKey.depth == Self.accountDepth else {
                return nil
            }

            publicKeys[account] = publicKey

            guard awaited.remove(account) != nil else {
                return nil
            }

            if onUpdated == nil {
                hasMissedUpdate = true
            }
            return onUpdated
        }
    }
}
