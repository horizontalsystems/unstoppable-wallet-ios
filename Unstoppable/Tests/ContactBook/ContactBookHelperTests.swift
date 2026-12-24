import Foundation
import Testing
@testable import WalletCore

struct ContactBookHelperTests {
    private let helper = ContactBookHelper()

    @Test func equalVersionsMergeAllContacts() {
        let local = ContactBook(version: 1, contacts: [contact("a", 50)], deletedContacts: [])
        let cloud = ContactBook(version: 1, contacts: [contact("b", 40)], deletedContacts: [])

        guard case let .merged(book) = helper.resolved(lhs: local, rhs: cloud) else {
            Issue.record("expected a merged book")
            return
        }

        #expect(book.version == 1)
        #expect(Set(book.contacts.map(\.uid)) == ["a", "b"])
    }

    /// A restore raises the version, and its book replaces the other one even where that has newer changes
    @Test func higherVersionReplacesTheWholeBook() {
        let older = ContactBook(version: 1, contacts: [contact("a", 150)], deletedContacts: [DeletedContact(uid: "b", deletedAt: 150)])
        let restored = ContactBook(version: 2, contacts: [contact("b", 40)], deletedContacts: [])

        guard case .right = helper.resolved(lhs: older, rhs: restored) else {
            Issue.record("expected the higher version on the right to win")
            return
        }
        guard case .left = helper.resolved(lhs: restored, rhs: older) else {
            Issue.record("expected the higher version on the left to win")
            return
        }
    }

    private func contact(_ uid: String, _ modifiedAt: TimeInterval) -> Contact {
        Contact(uid: uid, modifiedAt: modifiedAt, name: "Name", addresses: [])
    }
}
