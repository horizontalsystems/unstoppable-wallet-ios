import WalletCore

extension TestTags {
    static let thorchainNetworkAutoSelect = "thorchain_network_auto_select"
    static let thorchainNetworkSave = "thorchain_network_save"
    static let thorchainNetworkClose = "thorchain_network_close"

    static func thorchainNetworkEndpoint(_ id: String) -> String {
        "thorchain_network_endpoint_\(id)"
    }
}
