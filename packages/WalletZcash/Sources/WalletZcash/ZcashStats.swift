import WalletCore

extension StatPage {
    static let blockchainSettingsZcash = StatPage(rawValue: "blockchain_settings_zcash")
    static let blockchainSettingsZcashAdd = StatPage(rawValue: "blockchain_settings_zcash_add")
    static let zcashViewingKey = StatPage(rawValue: "zcash_viewing_key")
}

/// The events the core cases sent, with the same names and parameters.
extension StatEvent {
    static func addZcashNode(chainUid _: String) -> StatEvent {
        .custom(name: "add_zcash_node", params: nil)
    }

    static func deleteCustomZcashNode(chainUid _: String) -> StatEvent {
        .custom(name: "delete_custom_zcash_node", params: nil)
    }

    static var openBlockchainSettingsZcash: StatEvent {
        .custom(name: "open_page", params: [.page: StatPage.blockchainSettingsZcash.rawValue])
    }

    static func openBlockchainSettingsZcashAdd(chainUid _: String) -> StatEvent {
        .custom(name: "open_page", params: nil)
    }

    static func switchZcashNode(chainUid _: String, name _: String) -> StatEvent {
        .custom(name: "switch_zcash_node", params: nil)
    }

    /// The viewing key copied: the event the core `copy(entity:)` case sends, with the same entity value.
    static var copyZcashViewingKey: StatEvent {
        .custom(name: "copy", params: [.entity: "zcash_viewing_key"])
    }
}
