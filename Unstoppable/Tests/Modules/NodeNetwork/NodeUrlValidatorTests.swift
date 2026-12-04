import Foundation
import MarketKit
import Testing
@testable import WalletCore

struct NodeUrlValidatorTests {
    // MARK: EvmSyncSourceUrlValidator

    @Test func evmAcceptsHttpsAndWss() throws {
        let https = try EvmSyncSourceUrlValidator.validate(urlString: "https://rpc.example.com", blockchainType: .ethereum)
        #expect(https == URL(string: "https://rpc.example.com"))

        let wss = try EvmSyncSourceUrlValidator.validate(urlString: "wss://rpc.example.com/ws", blockchainType: .ethereum)
        #expect(wss == URL(string: "wss://rpc.example.com/ws"))
    }

    @Test func evmRejectsHttpForNonTron() {
        #expect(throws: EvmSyncSourceUrlValidator.ValidationError.invalid) {
            try EvmSyncSourceUrlValidator.validate(urlString: "http://rpc.example.com", blockchainType: .ethereum)
        }
    }

    @Test func tronAcceptsHttpAndRejectsWss() throws {
        let http = try EvmSyncSourceUrlValidator.validate(urlString: "http://api.trongrid.io", blockchainType: .tron)
        #expect(http == URL(string: "http://api.trongrid.io"))

        #expect(throws: EvmSyncSourceUrlValidator.ValidationError.invalid) {
            try EvmSyncSourceUrlValidator.validate(urlString: "wss://api.trongrid.io", blockchainType: .tron)
        }
    }

    @Test(arguments: ["rpc.example.com", "https://", "", "   "])
    func evmRejectsMissingHostOrScheme(urlString: String) {
        #expect(throws: EvmSyncSourceUrlValidator.ValidationError.invalid) {
            try EvmSyncSourceUrlValidator.validate(urlString: urlString, blockchainType: .ethereum)
        }
    }

    @Test func evmTrimsWhitespace() throws {
        let url = try EvmSyncSourceUrlValidator.validate(urlString: "  https://rpc.example.com \n", blockchainType: .ethereum)
        #expect(url == URL(string: "https://rpc.example.com"))
    }
}
