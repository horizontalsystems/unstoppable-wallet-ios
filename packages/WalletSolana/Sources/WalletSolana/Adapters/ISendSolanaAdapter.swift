import Foundation
import SolanaKit
import WalletCore

protocol ISendSolanaAdapter {
    func sendSol(toAddress: String, amount: Decimal, signer: any SolanaKit.ISigner) async throws -> SolanaKit.FullTransaction
    func sendSpl(mintAddress: String, toAddress: String, amount: Decimal, decimals: Int, signer: any SolanaKit.ISigner) async throws -> SolanaKit.FullTransaction
    func sendRawTransaction(rawTransaction: Data, signer: any SolanaKit.ISigner) async throws -> SolanaKit.FullTransaction
    func estimateFee(rawTransaction: Data) throws -> Decimal
    var fee: Decimal { get }
}
