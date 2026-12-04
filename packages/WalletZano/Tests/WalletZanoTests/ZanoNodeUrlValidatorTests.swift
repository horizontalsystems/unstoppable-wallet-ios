import Foundation
import Testing
@testable import WalletZano

/// The Zano cases of the app's `NodeUrlValidatorTests`.
struct ZanoNodeUrlValidatorTests {
    @Test(arguments: ["https://node.zano.org:443", "http://37.27.100.59:10500"])
    func zanoAcceptsHttpAndHttps(urlString: String) throws {
        let url = try ZanoNodeUrlValidator.validate(urlString: urlString)
        #expect(url == URL(string: urlString))
    }

    @Test(arguments: ["wss://node.zano.org", "ftp://node.zano.org"])
    func zanoRejectsOtherSchemes(urlString: String) {
        #expect(throws: ZanoNodeUrlValidator.ValidationError.invalid) {
            try ZanoNodeUrlValidator.validate(urlString: urlString)
        }
    }
}
