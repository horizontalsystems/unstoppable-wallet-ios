import Foundation
import Testing
@testable import Unstoppable
import WalletCore
import WalletZcash

/// The Zcash Receive screen's address list, in the app since the screen moved out of WalletZcash. Which kinds are
/// offered is pinned by WalletZcashTests' `ZcashReceiveAddressTypeTests`.
@MainActor
struct ZcashReceiveAddressSelectViewModelTests {
    @Test func selectionRowsFollowTheOfferedAddresses() {
        let rows = ZcashReceiveAddressSelectViewModel.viewItems(includesPostQuantum: true)

        #expect(rows.map(\.kind) == [.shielded, .transparent, .postQuantum])
        #expect(rows.map(\.title) == rows.map(\.kind.title))
        #expect(rows.map(\.description) == rows.map(\.kind.description))
    }

    @Test func everyAddressHasItsOwnTextsAndName() {
        let kinds = ZcashAddressKind.offered(includesPostQuantum: true)

        #expect(Set(kinds.map(\.title)).count == kinds.count)
        #expect(Set(kinds.map(\.description)).count == kinds.count)
        #expect(Set(kinds.map(\.identifier)).count == kinds.count)
    }

    @Test func postQuantumDescriptionIsLocalized() {
        #expect(ZcashAddressKind.postQuantum.description != "deposit.address_type.pq_transparent.description")
    }

    @Test func selectionStartsWithoutThePostQuantumAddress() {
        let viewModel = ZcashReceiveAddressSelectViewModel(offer: nil)

        #expect(viewModel.viewItems.map(\.kind) == [.shielded, .transparent])
    }
}
