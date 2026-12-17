import Testing
@testable import WalletCore

/// The phishing check status of the Enter Address input, the decision that a picked row goes on at once, and the
/// condition of the phishing alert on Send
struct AddressCheckStatusTests {
    private static let address = "0x95222290dd7278aa3ddd389cc1e1d165cc4bafe5"
    private static let clear = AddressViewModel.State.valid(resolvedAddress: ResolvedAddress(address: address, issueTypes: []))
    private static let flagged = AddressViewModel.State.valid(resolvedAddress: ResolvedAddress(address: address, issueTypes: [.phishing]))

    @Test func inactiveShowsNothing() {
        let states: [AddressViewModel.State] = [.empty, .invalid(nil), .checking, Self.clear, Self.flagged]

        for state in states {
            #expect(AddressCheckStatus.resolve(isActive: false, state: state, outcome: .detected) == nil)
            #expect(AddressCheckStatus.resolve(isActive: false, state: state, outcome: nil) == nil)
        }
    }

    @Test func emptyAndInvalidShowNothing() {
        let states: [AddressViewModel.State] = [.empty, .invalid(nil)]

        for state in states {
            #expect(AddressCheckStatus.resolve(isActive: true, state: state, outcome: nil) == nil)
        }
    }

    @Test func checking() {
        #expect(AddressCheckStatus.resolve(isActive: true, state: .checking, outcome: .checking) == .checking)
    }

    @Test func detected() {
        #expect(AddressCheckStatus.resolve(isActive: true, state: Self.flagged, outcome: .detected) == .detected)
    }

    @Test func notAvailable() {
        #expect(AddressCheckStatus.resolve(isActive: true, state: Self.clear, outcome: .notAvailable) == .notAvailable)
    }

    @Test func clear() {
        #expect(AddressCheckStatus.resolve(isActive: true, state: Self.clear, outcome: .clear) == .clear)
    }

    @Test func pickedRowFinishesWithItsOwnParse() {
        #expect(AddressRowSelection.finishes(pending: Self.address, parsedText: Self.address, isBlocked: false))
    }

    @Test func parseOfAnotherTextDoesNotFinish() {
        #expect(!AddressRowSelection.finishes(pending: Self.address, parsedText: "vitalik.eth", isBlocked: false))
    }

    @Test func blockedRowDoesNotFinish() {
        #expect(!AddressRowSelection.finishes(pending: Self.address, parsedText: Self.address, isBlocked: true))
    }

    @Test func phishingRaisesAlert() {
        #expect(!ResolvedAddress(address: Self.address, issueTypes: []).isPhishing)
        #expect(ResolvedAddress(address: Self.address, issueTypes: [.phishing]).isPhishing)
    }
}
