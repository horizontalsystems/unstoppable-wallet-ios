import WalletCore

extension TestTags {
    static let moneroNodeUrlInput = "monero_node_url_input"
    static let moneroNodeUrlScan = "monero_node_url_scan"
    static let moneroNodeUrlPaste = "monero_node_url_paste"
    static let moneroNodeUrlClear = "monero_node_url_clear"
    static let moneroNodeLoginInput = "monero_node_login_input"
    static let moneroNodeLoginPaste = "monero_node_login_paste"
    static let moneroNodeLoginClear = "monero_node_login_clear"
    static let moneroNodePasswordInput = "monero_node_password_input"
    static let moneroNodePasswordPaste = "monero_node_password_paste"
    static let moneroNodePasswordClear = "monero_node_password_clear"
    static let moneroNodePasswordEye = "monero_node_password_eye"
    static let moneroAccountsAdd = "monero_accounts_add"
    static let moneroAccountNameInput = "monero_account_name_input"

    static func moneroAccountRename(_ index: UInt32) -> String {
        "monero_account_rename_\(index)"
    }

    static let showMoneroKeyType = "show_monero_key_type"
    static let privateKeysMoneroPrivateKey = "private_keys_monero_private_key"
    static let publicKeysMoneroPublicKey = "public_keys_monero_public_key"
}
