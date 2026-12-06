import BigInt
import BitcoinCore
import EvmKit
import Foundation
import MarketKit
#if canImport(MoneroKit)
    import MoneroKit
#endif
import ThorChainKit
import TronKit
#if canImport(ZODLSwiftWalletSDK)
    import ZODLSwiftWalletSDK
#endif

/// returned by the SwapFinalQuote base class; no broadcaster accepts it
struct UnsupportedExecutable: ISwapExecutable {}

public struct EvmExecutable: ISwapExecutable {
    public let token: Token
    public let transactionData: TransactionData?
    public let gasPrice: GasPrice?
    public let gasLimit: Int?
    public let nonce: Int?
    public let mevProtectionAllowed: Bool
    public let approval: SwapApproval?
}

/// router-approve intent, exact amount; how it turns into on-chain approve call(s)
/// is the consuming broadcaster's decision, not encoded here
public struct SwapApproval {
    public let spender: EvmKit.Address
    public let token: EvmKit.Address
    public let amount: BigUInt
}

public extension SwapApproval {
    /// eip20 router-approve intent for the exact swap input; nil for a native tokenIn (no approve needed).
    static func build(spender: EvmKit.Address, tokenIn: Token, amountIn: Decimal) -> SwapApproval? {
        guard case let .eip20(tokenAddress) = tokenIn.type, let token = try? EvmKit.Address(hex: tokenAddress), let amount = tokenIn.rawAmount(amountIn) else {
            return nil
        }

        return SwapApproval(spender: spender, token: token, amount: amount)
    }
}

/// Tron, Solana and TON each have two execution shapes — a server-built transaction, or a plain
/// transfer the app builds itself for a USwap transfer route — so, like the Stellar executable, the
/// variants are cases of one executable: the broadcaster does one cast and an exhaustive switch.
public struct TronExecutable: ISwapExecutable {
    enum Kind {
        /// Server-built transaction (signed_transaction route): sign it and submit.
        case created(CreatedTransactionResponse)
        /// Plain transfer to a deposit address, built locally through the send kit.
        case transfer(TronTransferExecution)
    }

    let kind: Kind?
    public let transferIntent: TronTransferIntent?
    public let token: Token
}

/// plain transfer to a deposit address: the contract to sign and the fee limit from its estimate
public struct TronTransferExecution {
    public let contract: TronKit.Contract
    public let feeLimit: Int

    public init(contract: TronKit.Contract, feeLimit: Int) {
        self.contract = contract
        self.feeLimit = feeLimit
    }
}

/// plain p2p transfer description for routes that are a single token transfer;
/// how it is broadcast is the consuming broadcaster's decision
public struct TronTransferIntent {
    public let token: TronKit.Address
    public let receiver: TronKit.Address
    public let value: BigUInt

    public init(token: TronKit.Address, receiver: TronKit.Address, value: BigUInt) {
        self.token = token
        self.receiver = receiver
        self.value = value
    }
}

public struct UtxoExecutable: ISwapExecutable {
    public let token: Token
    public let sendParameters: SendParameters?
}

#if canImport(ZODLSwiftWalletSDK)
    public struct ZcashExecutable: ISwapExecutable {
        public let token: Token
        public let proposal: Proposal?
    }
#endif

public struct ThorChainExecutable: ISwapExecutable {
    enum Kind {
        /// No inbound vault: the swap is a MsgDeposit addressed to the chain.
        case deposit(asset: ThorChainKit.Asset)
        /// Maya and anything with a vault: an ordinary transfer into it.
        case send(recipient: ThorChainKit.Address)
    }

    public let token: Token
    let kind: Kind
    let amount: Decimal
    let memo: String
}

#if canImport(MoneroKit)
    public struct MoneroExecutable: ISwapExecutable {
        public let token: Token
        public let address: String
        public let amount: MoneroSendAmount
        public let priority: SendPriority
        public let memo: String?
    }
#endif
