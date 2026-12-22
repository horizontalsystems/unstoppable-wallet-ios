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
}
