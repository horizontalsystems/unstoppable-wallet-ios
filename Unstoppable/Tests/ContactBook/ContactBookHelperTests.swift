import Foundation
import Testing
@testable import WalletCore

/// The last full merge is at 100: local changes after it are not in the iCloud book yet
struct ContactBookHelperTests {
    private let helper = ContactBookHelper()

    @Test func newerLocalEditSurvivesAHigherCloudVersion() throws {
        let local = ContactBook(version: 1, contacts: [contact("a", 150, name: "Edited"), contact("old", 50)], deletedContacts: [])
        let cloud = ContactBook(version: 2, contacts: [contact("a", 120), contact("b", 120)], deletedContacts: [])

        let book = try merged(local: local, cloud: cloud)

        #expect(book.version == 2)
        // "old" was known to the restored book's author and is replaced with it
        #expect(Set(book.contacts.map(\.uid)) == ["a", "b"])
        #expect(book.contacts.first { $0.uid == "a" }?.name == "Edited")
    }

    @Test func newerLocalDeleteSurvivesAHigherCloudVersion() throws {
        let local = ContactBook(version: 1, contacts: [], deletedContacts: [DeletedContact(uid: "a", deletedAt: 150)])
        let cloud = ContactBook(version: 2, contacts: [contact("a", 120), contact("b", 120)], deletedContacts: [])

        let book = try merged(local: local, cloud: cloud)

        #expect(book.version == 2)
        #expect(book.contacts.map(\.uid) == ["b"])
        #expect(book.deleted.map(\.uid) == ["a"])
    }

    @Test func higherCloudVersionWinsWithoutNewerLocalChanges() {
        let local = ContactBook(version: 1, contacts: [contact("a", 50)], deletedContacts: [DeletedContact(uid: "c", deletedAt: 60)])
        let cloud = ContactBook(version: 2, contacts: [contact("b", 40)], deletedContacts: [])

        #expect(isRight(helper.resolved(lhs: local, rhs: cloud, lhsChangesAfter: 100)))
    }

    /// The local edit is older than the restored contact, so there is nothing to upload
    @Test func higherCloudVersionWinsWhenItHasNewerContents() {
        let local = ContactBook(version: 1, contacts: [contact("a", 150)], deletedContacts: [])
        let cloud = ContactBook(version: 2, contacts: [contact("a", 160)], deletedContacts: [])

        #expect(isRight(helper.resolved(lhs: local, rhs: cloud, lhsChangesAfter: 100)))
    }

    /// Whatever the time of the last merge, equal versions are merged in full
    @Test func equalVersionsMergeAllContacts() throws {
        let local = ContactBook(version: 1, contacts: [contact("a", 50)], deletedContacts: [])
        let cloud = ContactBook(version: 1, contacts: [contact("b", 40)], deletedContacts: [])

        let book = try merged(local: local, cloud: cloud)

        #expect(book.version == 1)
        #expect(Set(book.contacts.map(\.uid)) == ["a", "b"])
    }

    private func contact(_ uid: String, _ modifiedAt: TimeInterval, name: String = "Name") -> Contact {
        Contact(uid: uid, modifiedAt: modifiedAt, name: name, addresses: [])
    }

    private func merged(local: ContactBook, cloud: ContactBook) throws -> ContactBook {
        guard case let .merged(book) = helper.resolved(lhs: local, rhs: cloud, lhsChangesAfter: 100) else {
            throw NotMerged()
        }
        return book
    }

    private func isRight(_ result: ContactBookHelper.ResolveResult) -> Bool {
        if case .right = result {
            return true
        }
        return false
    }
}

private struct NotMerged: Error {}
