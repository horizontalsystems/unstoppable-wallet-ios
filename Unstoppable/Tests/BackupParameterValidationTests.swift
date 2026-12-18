import CommonCrypto
import Foundation
import Testing
@testable import WalletCore

struct BackupParameterValidationTests {
    @Test func historicalParametersStillRoundTrip() throws {
        let params = KdfParams(dklen: 32, n: 16384, p: 4, r: 8, salt: "unstoppable")
        let clear = Data("fixture".utf8)
        let passphrase = "Example-123!"
        let backup = try BackupCrypto.encrypt(data: clear, passphrase: passphrase, kdf: params)
        #expect(try backup.decrypt(passphrase: passphrase) == clear)
    }

    @Test func unsupportedCostsFailBeforeDerivation() {
        for params in [
            KdfParams(dklen: 32, n: UInt64.max, p: 4, r: 8, salt: "sample"),
            KdfParams(dklen: 32, n: 16384, p: UInt32.max, r: 8, salt: "sample"),
            KdfParams(dklen: -1, n: 16384, p: 4, r: 8, salt: "sample"),
            KdfParams(dklen: 32, n: 16384, p: 0, r: 0, salt: "sample"),
        ] {
            #expect(throws: CloudRestoreBackupListModule.RestoreError.self) {
                try BackupCryptoHelper.mac(pass: "test", message: Data(), kdf: params)
            }
        }
    }

    @Test func invalidCryptorInputThrows() {
        #expect(throws: BackupCryptoHelper.CodingError.self) {
            try BackupCryptoHelper.cryptCTR(iv: Data(count: 16), key: Data(), data: Data(), option: CCOperation(kCCEncrypt))
        }
    }
}
