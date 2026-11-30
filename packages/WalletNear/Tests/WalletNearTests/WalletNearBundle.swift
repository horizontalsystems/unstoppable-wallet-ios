import Foundation
@testable import WalletNear

/// WalletNear's resource bundle, for expectations that read its strings. `Bundle.module` is internal to each
/// package, and a file sees another module's internals only if it imports that module with `@testable`: here only
/// WalletNear's is visible, while a file that also imports `WalletCore` with `@testable` sees both.
let walletNearBundle = Bundle.module
