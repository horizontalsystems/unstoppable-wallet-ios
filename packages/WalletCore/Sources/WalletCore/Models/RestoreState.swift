import GRDB

public struct RestoreState: Codable {
    let accountId: String
    let blockchainUid: String
    public var shouldRestore: Bool
    public var initialRestored: Bool

    init(accountId: String, blockchainUid: String, shouldRestore: Bool = false, initialRestored: Bool = false) {
        self.accountId = accountId
        self.blockchainUid = blockchainUid
        self.shouldRestore = shouldRestore
        self.initialRestored = initialRestored
    }
}

extension RestoreState: FetchableRecord, PersistableRecord {
    enum Columns {
        static let accountId = Column(CodingKeys.accountId)
        static let blockchainUid = Column(CodingKeys.blockchainUid)
        static let shouldRestore = Column(CodingKeys.shouldRestore)
        static let initialRestored = Column(CodingKeys.initialRestored)
    }
}
