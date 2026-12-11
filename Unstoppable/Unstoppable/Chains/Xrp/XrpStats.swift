import WalletCore

extension StatPage {
    static let blockchainSettingsXrp = StatPage(rawValue: "blockchain_settings_xrp")
}

extension StatEvent {
    static var openBlockchainSettingsXrp: StatEvent {
        .custom(name: "open_page", params: [.page: StatPage.blockchainSettingsXrp.rawValue])
    }

    /// Sent without params, as the core case it replaces was.
    static var switchXrpNode: StatEvent {
        .custom(name: "switch_xrp_node", params: nil)
    }
}
