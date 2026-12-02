import WalletCore

extension StatPage {
    static let stellarSecretKey = StatPage(rawValue: "stellar_secret_key")
}

extension StatEvent {
    /// The secret key copied: the event the core `copy(entity:)` case sends, with the same entity value.
    static var copyStellarSecretKey: StatEvent {
        .custom(name: "copy", params: [.entity: "stellar_secret_key"])
    }
}
