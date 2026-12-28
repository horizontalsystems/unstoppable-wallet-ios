import BitcoinCore
import MarketKit
import WalletCore

class BitcoinAddress: WalletCore.Address {
    let tokenType: TokenType
    let scriptType: ScriptType

    init(raw: String, domain: String? = nil, blockchainType: BlockchainType, tokenType: TokenType, scriptType: ScriptType) {
        self.tokenType = tokenType
        self.scriptType = scriptType

        super.init(raw: raw, domain: domain, blockchainType: blockchainType)
    }
}
