import WalletCore

extension StatPage {
    static let blockchainSettingsZano = StatPage(rawValue: "blockchain_settings_zano")
    static let blockchainSettingsZanoAdd = StatPage(rawValue: "blockchain_settings_zano_add")
}

/// The events the core cases sent, with the same names and parameters.
extension StatEvent {
    static func addZanoNode(chainUid _: String) -> StatEvent {
        .custom(name: "add_zano_node", params: nil)
    }

    static func deleteCustomZanoNode(chainUid _: String) -> StatEvent {
        .custom(name: "delete_custom_zano_node", params: nil)
    }

    static var openBlockchainSettingsZano: StatEvent {
        .custom(name: "open_page", params: [.page: StatPage.blockchainSettingsZano.rawValue])
    }

    static func openBlockchainSettingsZanoAdd(chainUid _: String) -> StatEvent {
        .custom(name: "open_page", params: nil)
    }

    static func switchZanoNode(chainUid _: String, name _: String) -> StatEvent {
        .custom(name: "switch_zano_node", params: nil)
    }
}
