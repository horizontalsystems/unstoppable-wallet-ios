import Alamofire
import EvmKit
import Foundation
import Testing
@testable import WalletCore

struct MerkleTransactionSyncerTests {
    private static let hash = Data(repeating: 0xAB, count: 32)

    private static func transaction(blockNumber: Int? = nil) -> Transaction {
        Transaction(hash: hash, timestamp: 1, isFailed: false, blockNumber: blockNumber)
    }

    @Test func hashUnknownToMerkleWithPendingLocalTransactionFails() {
        let result = MerkleTransactionSyncer.result(merkleTransaction: nil, localTransaction: { Self.transaction() })

        guard case let .fail(tx) = result else {
            Issue.record("Expected fail, got \(result)")
            return
        }
        #expect(tx.isFailed)
        #expect(tx.hash == Self.hash)
        #expect(result.removesHash)
    }

    @Test func hashUnknownToMerkleWithMinedLocalTransactionIsOnlyCleared() {
        let result = MerkleTransactionSyncer.result(merkleTransaction: nil, localTransaction: { Self.transaction(blockNumber: 100) })

        guard case .remove = result else {
            Issue.record("Expected remove, got \(result)")
            return
        }
        #expect(result.removesHash)
    }

    @Test func localReadErrorIsThrown() {
        struct ReadError: Error {}

        #expect(throws: ReadError.self) {
            try MerkleTransactionSyncer.result(merkleTransaction: nil, localTransaction: { throw ReadError() })
        }
    }

    @Test func transactionReturnedByMerkleKeepsItsHashUntilMined() {
        let pending = MerkleTransactionSyncer.result(merkleTransaction: Self.transaction(), localTransaction: { nil })
        let mined = MerkleTransactionSyncer.result(merkleTransaction: Self.transaction(blockNumber: 100), localTransaction: { nil })

        guard case .update = pending, case .update = mined else {
            Issue.record("Expected update, got \(pending) and \(mined)")
            return
        }
        #expect(!pending.removesHash)
        #expect(mined.removesHash)
    }

    @Test func storedHashIsProtectedAndAnUnreadableStorageFailsClosed() {
        struct ReadError: Error {}

        #expect(MerkleTransactionSyncer.extra(isStored: { true }, logger: nil)[MerkleTransactionAdapter.protectedKey] as? Bool == true)
        #expect(MerkleTransactionSyncer.extra(isStored: { false }, logger: nil).isEmpty)
        #expect(MerkleTransactionSyncer.extra(isStored: { throw ReadError() }, logger: nil)[MerkleTransactionAdapter.protectedKey] as? Bool == true)
    }

    @Test func onlyTransportErrorsAreTransportFailures() {
        let timeout = URLError(.timedOut)

        #expect(MerkleTransactionSyncer.isTransportFailure(timeout))
        #expect(MerkleTransactionSyncer.isTransportFailure(AFError.sessionTaskFailed(error: timeout)))
        #expect(!MerkleTransactionSyncer.isTransportFailure(JsonRpcResponse.ResponseError.invalidResult(value: nil)))
    }
}
