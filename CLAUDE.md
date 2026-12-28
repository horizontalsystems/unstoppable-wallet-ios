# Unstoppable Wallet iOS

## Purpose

Unstoppable Wallet iOS is the iOS app of Unstoppable, a non-custodial multi-blockchain wallet by Horizontal Systems: storage and transfer of crypto, on-chain and provider swaps, market analytics, and WalletConnect. It is written in Swift, with SwiftUI and some UIKit still in place. Its Android counterpart is a separate app, in its own repository.

## Commands

- Open `Wallet.xcworkspace`. It holds the app project `Unstoppable/Unstoppable.xcodeproj`, the local Swift package `packages/WalletCore`, where nearly all the code lives, and the chain packages under `packages/` (today `packages/WalletNear`, `packages/WalletXrp`, `packages/WalletSolana`, `packages/WalletStellar`, `packages/WalletTon`, `packages/WalletZano`, `packages/WalletMonero`, `packages/WalletThorChain` and `packages/WalletZcash`). A chain package depends on `WalletCore` through its public plugin surface and holds no views, view models, analytics or host strings (no `import SwiftUI` or `UIKit`, no `.localized` against the host bundle). It carries only its non-view strings, if it has any, in its `Resources/Localizable.xcstrings` (ThorChain has none). A chain's screens, view models, stat constants and view strings live in the app: the code in `Unstoppable/Unstoppable/Chains/<X>/` (today Bitcoin, Monero, Near, Stellar, ThorChain, Xrp, Zano and Zcash; Solana and Ton have no screens of their own), the strings in `Unstoppable/Unstoppable/Resources/Strings/*.lproj/Localizable.strings`. The app registers every plugin, and the `<X>UI` provider of each chain that has a `Chains/<X>/` folder, in `Unstoppable/Unstoppable/App/AppRegistry.swift`; in the app target only that file and `Chains/<X>/` import a chain package. The Bitcoin family's plugin is not a chain package yet: it is still inside `WalletCore`, in `packages/WalletCore/Sources/WalletCore/Chains/Bitcoin/`, and `AppRegistry.swift` registers it and its `BitcoinUI` like the others. Each chain package has its own test target (`WalletNearTests`, `WalletXrpTests`, `WalletSolanaTests`, `WalletStellarTests`, `WalletTonTests`, `WalletZanoTests`, `WalletMoneroTests`, `WalletThorChainTests`, `WalletZcashTests`), run through the `Development` scheme with `-only-testing:WalletNearTests`, `-only-testing:WalletXrpTests`, `-only-testing:WalletSolanaTests`, `-only-testing:WalletStellarTests`, `-only-testing:WalletTonTests`, `-only-testing:WalletZanoTests`, `-only-testing:WalletMoneroTests`, `-only-testing:WalletThorChainTests` or `-only-testing:WalletZcashTests`.
- Before the first build, create `Unstoppable/Unstoppable/Configuration/Config.xcconfig` from `Config.template.xcconfig` in the same folder. The file holds API keys and is git-ignored.
- Schemes: `Development` (the `Debug-Dev` and `Release-Dev` configurations, the `.dev` bundle ids), `Production` (the `Debug-Prod` and `Release-Prod` configurations) and `E2E` (the `Debug-E2E` configuration, described in [`docs/e2e-build.md`](docs/e2e-build.md)). The unit-test target is `AppTests`, in `Unstoppable/Tests`.
- A change is checked to compile with `xcodebuild -workspace Wallet.xcworkspace -scheme Development -configuration Debug-Dev -destination 'platform=iOS Simulator,id=<udid>' build`, where `<udid>` is that of an available iPhone simulator from `xcrun simctl list devices available`. `packages/WalletCore` builds only for iOS, so `swift build`, which builds for macOS, does not apply. A build from a cold derived-data state runs longer than ten minutes, so it runs in the background.
- fastlane, through Bundler (`Gemfile`, Ruby from `.ruby-version`): the lanes are `dev` (builds `Development`, ad hoc, uploads to Firebase), `release` (builds `Production`, uploads to TestFlight), `match_readonly` and `match_generate` (provisioning profiles). Run one as `bundle exec fastlane <lane>`. GitHub Actions runs `dev` on pushes to `develop` and `release` on pushes to `master`; the release steps are in [`RELEASE.md`](RELEASE.md).

## Screens and tests

A new or changed control gets its `TestTags` name in the same change, per [`docs/test-identifiers.md`](docs/test-identifiers.md).

## Documentation

| Doc | What it covers |
|---|---|
| [`docs/test-identifiers.md`](docs/test-identifiers.md) | The names protocol, and how the app names its controls for UI tests: which controls get a name, its form, and where it sits |
| [`docs/e2e-build.md`](docs/e2e-build.md) | What the E2E build is: its configuration and flag, what the flag changes, the command that builds it for a simulator, and the conditions of a run |
| [`docs/CRYPTO_GUIDELINES.md`](docs/CRYPTO_GUIDELINES.md) | Review guidelines for a crypto wallet: secret material, randomness, and the iOS architecture conventions |
| [`appkb`](https://github.com/horizontalsystems/appkb) | The foundation of existing behaviour: what both apps do now, generated per release from the code. A task that changes behaviour says so, and its spec is then the foundation. Looked up as set out below the table |

appkb is looked up in the folder of a version, `kb-<version>`. A screen's behaviour is `docs/features/<platform>/<screen type name>.md`, found by the screen's type in the code. A task's steps are `docs/how-to/<task>.md`, and the text of an error is `docs/errors/<platform>/<string key>.md`. `xplatform.md` pairs the screens of the two platforms, and `docs/records.jsonl` holds the same records in machine form.
