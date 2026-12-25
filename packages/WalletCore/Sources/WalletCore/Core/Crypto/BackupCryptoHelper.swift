import CommonCrypto
import CryptoSwift
import Foundation
import HsCryptoKit
import HsExtensions
import Scrypt

public enum BackupCryptoHelper {
    static let defaultCypher = "aes-128-ctr"
    static let defaultKdf = "scrypt"

    private static func ivData(hex: String) throws -> Data { // initial vector for AES128 must be 16 bytes
        guard hex.count == 2 * kCCKeySizeAES128 else {
            throw CodingError.ivSizeError
        }

        guard let keyData = hex.hs.hexData else {
            throw CodingError.ivDataError
        }
        return keyData
    }

    static func cryptCTR(iv: Data, key: Data, data: Data, option: CCOperation) throws -> Data {
        guard iv.count == kCCBlockSizeAES128, key.count == kCCKeySizeAES256 else {
            throw CodingError.cryptError
        }
        var reference: CCCryptorRef?
        let status = key.withUnsafeBytes { key in
            iv.withUnsafeBytes { iv in
                CCCryptorCreateWithMode(option, CCMode(kCCModeCTR), CCAlgorithm(kCCAlgorithmAES), CCPadding(ccNoPadding), iv.baseAddress, key.baseAddress, key.count, nil, 0, 0, 0, &reference)
            }
        }
        guard status == kCCSuccess, let cryptor = reference else { throw CodingError.cryptError }
        defer { CCCryptorRelease(cryptor) }

        guard !data.isEmpty else { return Data() }
        var output = Data(count: data.count)
        var written = 0
        let update = output.withUnsafeMutableBytes { destination in
            data.withUnsafeBytes { source in
                CCCryptorUpdate(cryptor, source.baseAddress, source.count, destination.baseAddress, destination.count, &written)
            }
        }
        guard update == kCCSuccess, written == data.count else { throw CodingError.cryptError }
        return output
    }
}

extension BackupCryptoHelper {
    static func generateInitialVector(len: Int = 16) -> Data {
        Data(Array(0 ..< len).map { _ in UInt8.random(in: UInt8.min ... UInt8.max) })
    }

    /// Applies no limits to the cost: `N`, `r`, `p` and `dkLen` must be trusted constants, never values read from untrusted
    /// input such as a backup file, which could exhaust memory or time. Backups go through `deriveBackupKey`, which bounds them.
    public static func makeScrypt(pass: Data, salt: Data, dkLen: Int, N: UInt64, r: UInt32, p: UInt32) throws -> Data {
        guard let cost = Int(exactly: N) else { throw CloudRestoreBackupListModule.RestoreError.invalidBackup }
        let result: [UInt8]
        #if DEBUG
            result = try scrypt(
                password: pass.bytes,
                salt: salt.bytes,
                length: dkLen,
                N: N,
                r: r,
                p: p
            )
        #else
            let scryptVar = try Scrypt(
                password: pass.bytes,
                salt: salt.bytes,
                dkLen: dkLen,
                N: cost,
                r: Int(r),
                p: Int(p)
            )
            result = try scryptVar.calculate()
        #endif
        return Data(result)
    }

    private static func deriveBackupKey(pass: String, kdf: KdfParams) throws -> Data {
        // Both backup writers use N=16384, r=8, p=4. Bound memory (128*N*r)
        // and work before entering either implementation. Litecoin uses makeScrypt separately.
        guard kdf.dklen == 32, kdf.n >= 2, kdf.n.nonzeroBitCount == 1,
              kdf.r > 0, kdf.p > 0,
              kdf.n <= 524_288 / UInt64(kdf.r),
              kdf.n <= 2_097_152 / UInt64(kdf.r) / UInt64(kdf.p)
        else { throw CloudRestoreBackupListModule.RestoreError.invalidBackup }

        return try makeScrypt(pass: pass.hs.data, salt: kdf.salt.hs.data, dkLen: kdf.dklen, N: kdf.n, r: kdf.r, p: kdf.p)
    }

    static func AES128(operation: Operation, ivHex: String, pass: String, message: Data, kdf: KdfParams) throws -> Data {
        do {
            let key = try deriveBackupKey(pass: pass, kdf: kdf)
            let ivData = try ivData(hex: ivHex)

            return try cryptCTR(iv: ivData, key: key, data: message, option: operation.ccValue)
        } catch {
            if error is PKCS5.PBKDF2.Error || error is ScryptError {
                throw CodingError.cantCreateScryptKey(error)
            }
            throw error
        }
    }

    static func mac(pass: String, message: Data, kdf: KdfParams) throws -> Data {
        let key = try deriveBackupKey(pass: pass, kdf: kdf)
        let startIndex = kdf.dklen / 2
        let lastHalfKey = key.suffix(from: startIndex)
        let data = lastHalfKey + message

        return Crypto.sha3(data)
    }

    static func isValid(macHex: String, pass: String, message: Data, kdf: KdfParams) throws -> Bool {
        let sha3 = try mac(pass: pass, message: message, kdf: kdf)
        return macHex == sha3.hs.hex
    }
}

extension BackupCryptoHelper {
    enum Operation {
        case encrypt
        case decrypt

        var ccValue: CCOperation {
            switch self {
            case .encrypt: return CCOperation(kCCEncrypt)
            case .decrypt: return CCOperation(kCCDecrypt)
            }
        }
    }

    enum CodingError: Error {
        case cantCreateScryptKey(Error)
        case ivSizeError
        case ivDataError
        case cryptError
    }
}
