import BigInt
import BitcoinCore
import EvmKit
import Foundation
import MarketKit
import TronKit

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

/// transfer to a deposit address: the contract to sign, the fee limit from its estimate and, for a vault deposit, the memo
public struct TronTransferExecution {
    public let contract: TronKit.Contract
    public let feeLimit: Int
    /// The bytes for the transaction's `raw_data.data`. When non-nil, the transaction must not be sent without
    /// them: a vault deposit whose memo is missing cannot be matched and its funds are stranded.
    public let memo: Data?

    public init(contract: TronKit.Contract, feeLimit: Int, memo: Data? = nil) {
        self.contract = contract
        self.feeLimit = feeLimit
        self.memo = memo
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
