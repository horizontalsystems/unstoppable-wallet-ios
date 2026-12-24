import Foundation
import HsExtensions
import ObjectMapper
import Testing
import TronKit
@testable import WalletCore

/// A Tron vault deposit is the server's transaction, which carries the memo. Without one the route must be
/// refused: a plain transfer has no memo, and THORChain cannot match it.
struct USwapTronVaultDepositTests {
    private typealias Api = USwapMultiSwapApi
    private typealias Builder = USwapTronFinalQuoteBuilder

    private static let memo = "=:r:thor1dheycdevq39qlkxs2a6wuuzyn4aqxhve4qxtxt:5944047459:uws:100"
    private static let txId = "edb9f19ca5f02bce78e114396533d1d8ab4baccc591bd43f79854008485c5aba"

    @Test func usesTheServerTransactionUnchanged() throws {
        let execution = try Self.vaultDeposit(unsignedTx: ["kind": "tron", "tx": Self.transaction])
        let json = try #require(try Builder.serverTransaction(execution: execution))
        let transaction = try Mapper<CreatedTransactionResponse>().map(JSON: json)

        #expect(transaction.txID.hs.hex == Self.txId)
        #expect(transaction.rawDataHex.hs.hex == Self.transaction["raw_data_hex"] as? String)
        #expect(transaction.rawDataMap["data"] as? String == Data(Self.memo.utf8).hs.hex)

        #expect(execution.depositAddress == "TZ1v8PS4QQbWnbWT7UeVzJ23A6sX7gjxfr")
        #expect(execution.depositInstruction()?.attachment == .text(Self.memo))
    }

    @Test func refusesVaultDepositWithoutTronTransaction() throws {
        let unusable: [Any?] = [
            nil,
            NSNull(),
            ["tx": Self.transaction],
            ["kind": "evm", "tx": Self.transaction],
            ["kind": "tron"],
            ["kind": "tron", "tx": NSNull()],
            ["kind": "tron", "tx": "0a0227e2"],
            ["kind": "tron", "tx": [Self.transaction]],
        ]

        for unsignedTx in unusable {
            let execution = try Self.vaultDeposit(unsignedTx: unsignedTx)

            #expect {
                try Builder.serverTransaction(execution: execution)
            } throws: { error in
                guard case USwapMultiSwapProvider.SwapError.noTransactionData = error else {
                    return false
                }
                return true
            }
        }
    }

    @Test func transferRouteHasNoServerTransaction() throws {
        let unsignedTx = Api.SignableTx(kind: "tron", json: [:], innerTx: Self.transaction, message: nil, psbt: nil, xdr: nil)
        let transfer = Api.Execution.transfer(chain: "tron", depositAddress: "deposit", amount: nil, attachment: nil, unsignedTx: unsignedTx)

        #expect(try Builder.serverTransaction(execution: transfer) == nil)
        #expect(try Builder.serverTransaction(execution: nil) == nil)
    }

    /// The shape of a production preview, TRX to RUNE.
    private static func vaultDeposit(unsignedTx: Any?) throws -> Api.Execution {
        var delivery: [String: Any] = ["kind": "cosmos_memo"]
        delivery["unsignedTx"] = unsignedTx

        return try Mapper<Api.ExecutionResponse>().map(JSON: [
            "method": "thorchain_deposit",
            "protocol": "THORCHAIN",
            "chain": "TRON",
            "inboundAddress": "TZ1v8PS4QQbWnbWT7UeVzJ23A6sX7gjxfr",
            "amount": "100",
            "asset": "TRON.TRX",
            "memo": memo,
            "expiry": "1798093395",
            "delivery": delivery,
        ]).execution
    }

    private static let transaction: [String: Any] = [
        "raw_data": [
            "ref_block_bytes": "27e2",
            "ref_block_hash": "5faafa41f4604507",
            "expiration": 1_798_092_564_000,
            "data": Data(memo.utf8).hs.hex,
            "contract": [[
                "type": "TransferContract",
                "parameter": [
                    "type_url": "type.googleapis.com/protocol.TransferContract",
                    "value": [
                        "owner_address": "41eca9bc828a3005b9a3b909f2cc5c2a54794de05f",
                        "to_address": "41fcce0e356a4bdf657c1a62c343bf965b039e517b",
                        "amount": 100_000_000,
                    ] as [String: Any],
                ] as [String: Any],
            ] as [String: Any]],
            "timestamp": 1_798_092_504_000,
        ] as [String: Any],
        "raw_data_hex": "0a0227e222085faafa41f460450740a0ccacb5aa3452423d3a723a74686f7231646865796364657671" +
            "3339716c6b78733261367775757a796e346171786876653471787478743a353934343034373435393a7577733a3130305a68080112640a2d" +
            "747970652e676f6f676c65617069732e636f6d2f70726f746f636f6c2e5472616e73666572436f6e747261637412330a1541eca9bc828a30" +
            "05b9a3b909f2cc5c2a54794de05f121541fcce0e356a4bdf657c1a62c343bf965b039e517b1880c2d72f70c0f7a8b5aa34",
        "txID": txId,
        "visible": false,
    ]
}
