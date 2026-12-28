import WalletCore

extension TestTags {
    static let thorchainNetworkAutoSelect = "thorchain_network_auto_select"
    static let thorchainNetworkSave = "thorchain_network_save"
    static let thorchainNetworkClose = "thorchain_network_close"

    static func thorchainNetworkEndpoint(_ id: String) -> String {
        "thorchain_network_endpoint_\(id)"
    }

    static let tokenBonded = "token_bonded"

    static let thorchainBondsClose = "thorchain_bonds_close"
    static let thorchainBondsTotal = "thorchain_bonds_total"
    static let thorchainBondsEarned = "thorchain_bonds_earned"
    static let thorchainBondsNextReward = "thorchain_bonds_next_reward"
    static let thorchainBondsShowHidden = "thorchain_bonds_show_hidden"
    static let thorchainBondsFindNode = "thorchain_bonds_find_node"
    static let thorchainBondsEnterNode = "thorchain_bonds_enter_node"
    static let thorchainBondsSheetBondMore = "thorchain_bonds_sheet_bond_more"
    static let thorchainBondsSheetUnbond = "thorchain_bonds_sheet_unbond"

    static func thorchainBondsNode(_ nodeAddress: String) -> String {
        "thorchain_bonds_node_\(nodeAddress)"
    }

    static func thorchainBondsNodeHide(_ nodeAddress: String) -> String {
        "thorchain_bonds_node_hide_\(nodeAddress)"
    }

    static func thorchainBondsRequest(_ nodeAddress: String) -> String {
        "thorchain_bonds_request_\(nodeAddress)"
    }

    static let thorchainBondNodesRetry = "thorchain_bond_nodes_retry"

    static func thorchainBondNodesItem(_ nodeAddress: String) -> String {
        "thorchain_bond_nodes_item_\(nodeAddress)"
    }

    static let thorchainBondNodeCopyAddress = "thorchain_bond_node_copy_address"
    static let thorchainBondNodeStatus = "thorchain_bond_node_status"
    static let thorchainBondNodeOperatorFee = "thorchain_bond_node_operator_fee"
    static let thorchainBondNodeMinBond = "thorchain_bond_node_min_bond"
    static let thorchainBondNodeTotalBond = "thorchain_bond_node_total_bond"
    static let thorchainBondNodeTargetBond = "thorchain_bond_node_target_bond"
    static let thorchainBondNodeProfile = "thorchain_bond_node_profile"
    static let thorchainBondNodeBond = "thorchain_bond_node_bond"
    static let thorchainBondNodeRequest = "thorchain_bond_node_request"
    static let thorchainBondNodeRequestPending = "thorchain_bond_node_request_pending"
    static let thorchainBondNodeRetry = "thorchain_bond_node_retry"

    static let thorchainBondFormAmountInput = "thorchain_bond_form_amount_input"
    static let thorchainBondFormFiatInput = "thorchain_bond_form_fiat_input"
    static let thorchainBondFormClear = "thorchain_bond_form_clear"
    static let thorchainBondFormNode = "thorchain_bond_form_node"
    static let thorchainBondFormNodeStatus = "thorchain_bond_form_node_status"
    static let thorchainBondFormOperatorFee = "thorchain_bond_form_operator_fee"
    static let thorchainBondFormError = "thorchain_bond_form_error"
    static let thorchainBondFormRetry = "thorchain_bond_form_retry"
    static let thorchainBondFormNext = "thorchain_bond_form_next"

    static func thorchainBondFormPercent(_ percent: Int) -> String {
        "thorchain_bond_form_percent_\(percent)"
    }

    static let thorchainBondNodeAddressInput = "thorchain_bond_node_address_input"
    static let thorchainBondNodeAddressPaste = "thorchain_bond_node_address_paste"
    static let thorchainBondNodeAddressScan = "thorchain_bond_node_address_scan"
    static let thorchainBondNodeAddressClear = "thorchain_bond_node_address_clear"
    static let thorchainBondNodeAddressDone = "thorchain_bond_node_address_done"
    static let thorchainBondNodeAddressClose = "thorchain_bond_node_address_close"

    static let thorchainWhitelistRequestAmountInput = "thorchain_whitelist_request_amount_input"
    static let thorchainWhitelistRequestFiatInput = "thorchain_whitelist_request_fiat_input"
    static let thorchainWhitelistRequestClear = "thorchain_whitelist_request_clear"
    static let thorchainWhitelistRequestMinBond = "thorchain_whitelist_request_min_bond"
    static let thorchainWhitelistRequestError = "thorchain_whitelist_request_error"
    static let thorchainWhitelistRequestWarning = "thorchain_whitelist_request_warning"
    static let thorchainWhitelistRequestNext = "thorchain_whitelist_request_next"
    static let thorchainWhitelistRequestRetry = "thorchain_whitelist_request_retry"

    static func thorchainWhitelistRequestPercent(_ percent: Int) -> String {
        "thorchain_whitelist_request_percent_\(percent)"
    }
}
