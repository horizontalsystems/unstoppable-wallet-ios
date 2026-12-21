import Foundation
import GRDB

class MerkleTransactionHash: Record {
    let transactionHash: Data

    init(transactionHash: Data) {
        self.transactionHash = transactionHash

        super.init()
    }

    override class var databaseTableName: String {
        "merkleTransactionHashes"
    }

    enum Columns: String, ColumnExpression, CaseIterable {
        case transactionHash
    }

    required init(row: Row) throws {
        // The `Data` subscript of a row traps on NULL and on a value of another type, so the raw value is converted here.
        let databaseValue: DatabaseValue = row[Columns.transactionHash]

        guard let transactionHash = Data.fromDatabaseValue(databaseValue) else {
            throw DecodeError.invalidTransactionHash
        }

        self.transactionHash = transactionHash

        try super.init(row: row)
    }

    override func encode(to container: inout PersistenceContainer) throws {
        container[Columns.transactionHash] = transactionHash
    }
}

extension MerkleTransactionHash {
    enum DecodeError: Error {
        case invalidTransactionHash
    }
}
