import Foundation
@testable import WalletStellar

/// WalletStellar's resource bundle, for expectations that read its strings. `Bundle.module` is internal to each
/// package, and a file sees another module's internals only if it imports that module with `@testable`: here only
/// WalletStellar's is visible, while a file that also imports `WalletCore` with `@testable` sees both.
let walletStellarBundle = Bundle.module
