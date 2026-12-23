import WalletCore

extension StatPage {
    static let blockchainSettingsZcash = StatPage(rawValue: "blockchain_settings_zcash")
    static let blockchainSettingsZcashAdd = StatPage(rawValue: "blockchain_settings_zcash_add")
    static let zcashViewingKey = StatPage(rawValue: "zcash_viewing_key")
}

/// The events the core cases sent, with the same names and wire parameters.
extension StatEvent {
    static var addZcashNode: StatEvent {
        .custom(name: "add_zcash_node", params: nil)
    }

    static var deleteCustomZcashNode: StatEvent {
        .custom(name: "delete_custom_zcash_node", params: nil)
    }

    static var openBlockchainSettingsZcash: StatEvent {
        .custom(name: "open_page", params: [.page: StatPage.blockchainSettingsZcash.rawValue])
    }

    /// Sent without a page, as the core case was.
    static var openBlockchainSettingsZcashAdd: StatEvent {
        .custom(name: "open_page", params: nil)
    }

    static var switchZcashNode: StatEvent {
        .custom(name: "switch_zcash_node", params: nil)
    }

    /// The viewing key copied: the event the core `copy(entity:)` case sends, with the same entity value.
    static var copyZcashViewingKey: StatEvent {
        .custom(name: "copy", params: [.entity: "zcash_viewing_key"])
    }
}
