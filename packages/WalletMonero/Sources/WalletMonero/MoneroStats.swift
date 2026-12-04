import WalletCore

extension StatPage {
    static let blockchainSettingsMonero = StatPage(rawValue: "blockchain_settings_monero")
    static let blockchainSettingsMoneroAdd = StatPage(rawValue: "blockchain_settings_monero_add")
    static let moneroPrivateKeys = StatPage(rawValue: "monero_private_keys")
    static let moneroPublicKeys = StatPage(rawValue: "monero_public_keys")
}

/// The events the core cases sent, with the same names and parameters.
extension StatEvent {
    static func addMoneroNode(chainUid _: String) -> StatEvent {
        .custom(name: "add_monero_node", params: nil)
    }

    static func deleteCustomMoneroNode(chainUid _: String) -> StatEvent {
        .custom(name: "delete_custom_monero_node", params: nil)
    }

    static var openBlockchainSettingsMonero: StatEvent {
        .custom(name: "open_page", params: [.page: StatPage.blockchainSettingsMonero.rawValue])
    }

    static func openBlockchainSettingsMoneroAdd(chainUid _: String) -> StatEvent {
        .custom(name: "open_page", params: nil)
    }

    static func switchMoneroNode(chainUid _: String, name _: String) -> StatEvent {
        .custom(name: "switch_monero_node", params: nil)
    }

    /// A key copied: the event the core `copy(entity:)` case sends, with the same entity value.
    static var copyMoneroKey: StatEvent {
        .custom(name: "copy", params: [.entity: "monero_key"])
    }

    /// A key type selected: the event the core `select(entity:)` case sends, with the same entity value.
    static var selectMoneroKeyType: StatEvent {
        .custom(name: "select", params: [.entity: "monero_key_type"])
    }
}
