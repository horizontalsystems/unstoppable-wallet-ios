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

    @Test func selectionRowsFollowTheOfferedAddresses() {
        let rows = ZcashReceiveAddressSelectViewModel.viewItems(includesPostQuantum: true)

        #expect(rows.map(\.addressType) == [.shielded, .transparent, .postQuantum])
        #expect(rows.map(\.title) == rows.map(\.addressType.title))
        #expect(rows.map(\.description) == rows.map(\.addressType.description))
    }

    @Test func everyAddressHasItsOwnTextsAndName() {
        let types = ZcashReceiveAddressType.offered(includesPostQuantum: true)

        #expect(Set(types.map(\.title)).count == types.count)
        #expect(Set(types.map(\.description)).count == types.count)
        #expect(Set(types.map(\.identifier)).count == types.count)
    }

    @Test func postQuantumTextsAreLocalized() {
        #expect(ZcashReceiveAddressType.postQuantum.title != "deposit.address_type.pq_transparent")
        #expect(ZcashReceiveAddressType.postQuantum.description != "deposit.address_type.pq_transparent.description")
    }

    @Test func selectionStartsWithoutThePostQuantumAddress() {
        let viewModel = ZcashReceiveAddressSelectViewModel(adapter: nil)

        #expect(viewModel.viewItems.map(\.addressType) == [.shielded, .transparent])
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
