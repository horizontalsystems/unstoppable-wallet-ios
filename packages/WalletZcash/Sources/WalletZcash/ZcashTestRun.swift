import Foundation

/// Whether the process is a test run, where the Zcash code runs without a registered plugin. XCTest is loaded in every
/// test bundle of this project, Swift Testing ones included, and never in the app.
enum ZcashTestRun {
    static let isActive = NSClassFromString("XCTestCase") != nil
}
