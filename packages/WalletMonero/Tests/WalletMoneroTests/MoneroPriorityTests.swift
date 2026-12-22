import MoneroKit
import Testing
@testable import WalletMonero

/// The fee screen picks a priority by its position in `MoneroPriority.allCases`, and the send pays the fee of the kit
/// priority it maps to.
struct MoneroPriorityTests {
    @Test func casesFollowTheKitOrder() {
        #expect(MoneroPriority.allCases.map(\.kit) == MoneroKit.SendPriority.allCases)
    }

    @Test func mappingRoundTrips() {
        for kitPriority in MoneroKit.SendPriority.allCases {
            #expect(MoneroPriority(kitPriority).kit == kitPriority)
        }
    }
}
