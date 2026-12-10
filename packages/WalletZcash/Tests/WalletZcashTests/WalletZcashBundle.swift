import Foundation
@testable import WalletZcash

/// WalletZcash's resource bundle, for expectations that read its strings. `Bundle.module` is internal to each
/// package, and a file sees another module's internals only if it imports that module with `@testable`: here only
/// WalletZcash's is visible, while a file that also imports `WalletCore` with `@testable` sees both.
let walletZcashBundle = Bundle.module
