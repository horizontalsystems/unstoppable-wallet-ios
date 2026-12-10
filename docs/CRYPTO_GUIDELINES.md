# Crypto Wallet Review Guidelines

Consumed by automated code review (CodeRabbit) and by human reviewers.

## 1. Secret material

**Secret material** = mnemonic phrases, BIP-39 seeds, private keys,
extended private keys, signing keys, passphrases, PINs.

- MUST NOT appear in logs, analytics, crash reports, telemetry.
- MUST NOT be written to clipboard automatically or from background
  business logic.
- Clipboard copy is allowed only as an explicit user action from a
  sensitive-data screen, ideally with a confirmation step and routed
  through the app's centralized clipboard helper.
- MUST NOT be persisted in `UserDefaults`, plist, or plain files.
- Acceptable storage only: Keychain (`SecItemAdd`) with
  `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` or stricter.
- Key screens of chain plugins: only private-key rows
  (`KeyScreensUI.privateKeyItems`, legacy
  `AccountCapability.privateKeyItems`) sit behind the private-key unlock
  gate. The destinations of public-key rows (`KeyScreensUI.publicKeyItems`,
  legacy `AccountCapability.publicKeyItems`) MUST NOT read secret material
  from `account.type` (mnemonic, private key, extended private key); they
  show only public or viewing data.
- Restore-settings handlers (`RestoreSettingsCapability` and
  `RestoreSettingsUI` `restoreSettingsHandlers`) keep only public or
  viewing data derived from `account.type`: a seed or private key may be
  derived inside `instance(blockchainType:accountType:)` but MUST NOT be
  kept in the returned handler, logged, persisted or sent, and neither
  may the `AccountType` itself.

## 2. Randomness

Cryptographic randomness MUST use:
- `SecRandomCopyBytes` or `CryptoKit`.

`arc4random`, `Int.random`, and `Double.random` are prohibited in any code
path deriving nonces, salts, IVs, or private keys.

## 3. iOS architecture (project conventions)

- Modal presentation through `Coordinator.shared` only. No direct
  `.sheet` / `.fullScreenCover` / UIKit `present` in SwiftUI views.
- Mutations of `@Published` from `Task { ... }` go through
  `@MainActor` methods.
- Push navigation via `NavigationPath` + `navigationDestination(for:)`.
- `.xcodeproj/project.pbxproj`, `.xcconfig`, `.entitlements`,
  `Info.plist` — edited only through Xcode, not by hand.
