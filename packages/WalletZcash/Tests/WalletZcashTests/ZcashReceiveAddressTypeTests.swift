import Foundation
import Testing
@testable import WalletZcash

struct ZcashReceiveAddressTypeTests {
    @Test func accountWithoutPostQuantumAddressIsOfferedTwoAddresses() {
        #expect(ZcashReceiveAddressType.offered(includesPostQuantum: false) == [.shielded, .transparent])
    }

    @Test func postQuantumAddressIsOfferedLast() {
        #expect(ZcashReceiveAddressType.offered(includesPostQuantum: true) == [.shielded, .transparent, .postQuantum])
    }

    @Test func offeredKindsFollowTheOfferedAddresses() {
        #expect(ZcashAddressKind.offered(includesPostQuantum: false) == [.shielded, .transparent])
        #expect(ZcashAddressKind.offered(includesPostQuantum: true) == [.shielded, .transparent, .postQuantum])
        #expect(ZcashAddressKind.offered(includesPostQuantum: true).map(\.title) == ZcashReceiveAddressType.offered(includesPostQuantum: true).map(\.title))
    }

    @Test func everyAddressHasItsOwnTitle() {
        let types = ZcashReceiveAddressType.offered(includesPostQuantum: true)

        #expect(Set(types.map(\.title)).count == types.count)
    }

    @Test func postQuantumTitleIsLocalized() {
        #expect(ZcashReceiveAddressType.postQuantum.title != "deposit.address_type.pq_transparent")
    }

    // MARK: what a received transaction arrived at

    @Test func aTransactionOfShieldedOutputsArrivedAtAShieldedAddress() {
        #expect(ZcashReceiveAddressType.received([(isTransparent: false, isPostQuantum: false)]) == .shielded)
    }

    @Test func aPublicOutputArrivedAtATransparentAddress() {
        #expect(ZcashReceiveAddressType.received([(isTransparent: true, isPostQuantum: false)]) == .transparent)
    }

    @Test func aPostQuantumOutputArrivedAtThePostQuantumAddress() {
        #expect(ZcashReceiveAddressType.received([(isTransparent: true, isPostQuantum: true)]) == .postQuantum)
        // it names the transaction even next to other outputs
        #expect(ZcashReceiveAddressType.received([(isTransparent: false, isPostQuantum: false), (isTransparent: true, isPostQuantum: true)]) == .postQuantum)
    }

    @Test func aTransactionWithoutReceivedOutputsArrivedNowhere() {
        #expect(ZcashReceiveAddressType.received([]) == nil)
    }
}
