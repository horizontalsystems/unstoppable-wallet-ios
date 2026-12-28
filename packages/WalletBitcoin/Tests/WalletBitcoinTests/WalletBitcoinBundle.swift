import Foundation
@testable import WalletBitcoin

/// WalletBitcoin's resource bundle, for expectations that read its strings. `Bundle.module` is internal to each
/// package, and a file sees another module's internals only if it imports that module with `@testable`: here only
/// WalletBitcoin's is visible, while a file that also imports `WalletCore` with `@testable` sees both.
let walletBitcoinBundle = Bundle.module
