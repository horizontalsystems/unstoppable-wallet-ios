import WalletCore

extension StatPage {
    static let blockchainSettingsZano = StatPage(rawValue: "blockchain_settings_zano")
    static let blockchainSettingsZanoAdd = StatPage(rawValue: "blockchain_settings_zano_add")
}

/// The events the core cases sent, with the same names and wire parameters.
extension StatEvent {
    static var addZanoNode: StatEvent {
        .custom(name: "add_zano_node", params: nil)
    }

    static var deleteCustomZanoNode: StatEvent {
        .custom(name: "delete_custom_zano_node", params: nil)
    }

    static var openBlockchainSettingsZano: StatEvent {
        .custom(name: "open_page", params: [.page: StatPage.blockchainSettingsZano.rawValue])
    }

    /// Sent without a page, as the core case was.
    static var openBlockchainSettingsZanoAdd: StatEvent {
        .custom(name: "open_page", params: nil)
    }

    static var switchZanoNode: StatEvent {
        .custom(name: "switch_zano_node", params: nil)
    }
}
