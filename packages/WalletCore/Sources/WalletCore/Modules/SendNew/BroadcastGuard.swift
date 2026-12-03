import Foundation

enum BroadcastGuard {
    /// The build flag decides whether a send is refused, with one exception: a UI test that sends
    /// real tokens launches the app with the `allowBroadcast` launch argument set to `true`.
    static func check() throws {
        if AppEnvironment.isE2E, !BroadcastPermission.allowedByLaunch {
            throw BroadcastDisabledError()
        }
    }
}

/// The E2E build's one way past the broadcast guard. Maestro passes a launch argument as
/// `-allowBroadcast true`, which lands in the volatile arguments domain of `UserDefaults`; nothing
/// stores it, so each launch decides afresh. Release builds never read it.
enum BroadcastPermission {
    static let launchArgument = "allowBroadcast"

    static var allowedByLaunch: Bool {
        guard AppEnvironment.isE2E else {
            return false
        }
        let value = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)[launchArgument]
        return (value as? String) == "true" || (value as? Bool) == true
    }
}

struct BroadcastDisabledError: LocalizedError {
    /// A literal on purpose: it shows only in the E2E build and matches Android's message.
    var errorDescription: String? {
        "Broadcasting is disabled in E2E builds"
    }
}
