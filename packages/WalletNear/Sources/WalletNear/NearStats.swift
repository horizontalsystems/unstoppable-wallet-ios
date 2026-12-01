import WalletCore

extension StatPage {
    static let blockchainSettingsNear = StatPage(rawValue: "blockchain_settings_near")
}

extension StatEvent {
    static var openBlockchainSettingsNear: StatEvent {
        .custom(name: "open_page", params: [.page: StatPage.blockchainSettingsNear.rawValue])
    }

    /// Sent without params, as the core case it replaces was.
    static func switchNearNode(chainUid _: String, name _: String) -> StatEvent {
        .custom(name: "switch_near_node", params: nil)
    }
}
