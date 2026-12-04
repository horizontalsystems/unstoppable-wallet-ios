import Foundation
import Testing
@testable import WalletMonero

/// The Monero cases of the app's `NodeUrlValidatorTests`.
struct MoneroNodeUrlValidatorTests {
    @Test func moneroRequiresHttps() {
        #expect(throws: MoneroNodeUrlValidator.ValidationError.invalid) {
            try MoneroNodeUrlValidator.validate(urlString: "http://node.io:18081")
        }
    }

    @Test func moneroRequiresPort() {
        #expect(throws: MoneroNodeUrlValidator.ValidationError.portRequired) {
            try MoneroNodeUrlValidator.validate(urlString: "https://node.io")
        }
    }

    @Test func moneroAcceptsHttpsWithPort() throws {
        let url = try MoneroNodeUrlValidator.validate(urlString: "https://node.io:18081")
        #expect(url == URL(string: "https://node.io:18081"))
    }

    @Test func moneroRejectsMissingHost() {
        #expect(throws: MoneroNodeUrlValidator.ValidationError.invalid) {
            try MoneroNodeUrlValidator.validate(urlString: "https:80")
        }
    }

    @Test func canonicalDefaultsPorts() throws {
        let https = try #require(URL(string: "https://node.io"))
        let http = try #require(URL(string: "http://node.io"))

        #expect(MoneroNodeUrlValidator.canonical(url: https) == "node.io:443")
        #expect(MoneroNodeUrlValidator.canonical(url: http) == "node.io:80")
    }

    @Test func canonicalHandlesBareHostPort() throws {
        let legacy = try #require(URL(string: "node.io:18081"))
        let https = try #require(URL(string: "https://node.io:18081"))

        #expect(MoneroNodeUrlValidator.canonical(url: legacy) == "node.io:18081")
        #expect(MoneroNodeUrlValidator.canonical(url: legacy) == MoneroNodeUrlValidator.canonical(url: https))
    }
}
