import Foundation
import GRDB

/// An address sent to on a network, kept for the Recents tab of the Enter Address screen
final class RecentAddressRecord: Record {
    let blockchainUid: String
    /// The address lowercased: a repeated send to the same address replaces its row whatever the case
    let addressKey: String
    /// The address as it was sent
    let address: String
    let timestamp: TimeInterval

    init(blockchainUid: String, address: String, timestamp: TimeInterval) {
        self.blockchainUid = blockchainUid
        addressKey = address.lowercased()
        self.address = address
        self.timestamp = timestamp

        super.init()
    }

    override class var databaseTableName: String {
        "RecentAddressRecord"
    }

    enum Columns: String, ColumnExpression {
        case blockchainUid
        case addressKey
        case address
        case timestamp
    }

    required init(row: Row) throws {
        blockchainUid = row[Columns.blockchainUid]
        addressKey = row[Columns.addressKey]
        address = row[Columns.address]
        timestamp = row[Columns.timestamp]

        try super.init(row: row)
    }

    override func encode(to container: inout PersistenceContainer) throws {
        container[Columns.blockchainUid] = blockchainUid
        container[Columns.addressKey] = addressKey
        container[Columns.address] = address
        container[Columns.timestamp] = timestamp
    }
}
