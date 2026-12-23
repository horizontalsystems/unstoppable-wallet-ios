import Clibsodium
import Foundation
import ZODLSwiftWalletSDK

/// The post-quantum address a transaction spent from, read from its raw bytes.
///
/// A shielded spend names no address, so a transaction funded only by shielded notes has no sender to show.
/// A post-quantum spend (ZIP 273) reveals the script its coin was locked to, and the address is the hash of
/// that script; the network checks the hash against the coin, so the address cannot be made up. An ordinary
/// transparent spend reveals a public key only, and what kind of output it spent is a guess from the shape of
/// its script: such an input names no sender here.
///
/// The result is shown and nothing else: a transaction this reader cannot follow has no sender.
enum ZcashTransactionSenders {
    /// The address of the first post-quantum input locked to one key: the one a received transaction shows as
    /// its sender. The inputs after it are not read.
    static func sender(raw: Data, networkType: NetworkType) -> String? {
        for input in inputs(raw: raw) ?? [] {
            if case let .postQuantum(inputScript) = input, let address = postQuantumAddress(inputScript: inputScript, networkType: networkType) {
                return address
            }
        }
        return nil
    }

    enum Input: Equatable {
        /// The signature script of an ordinary transparent input
        case legacy(scriptSig: Data)
        /// The input script of a post-quantum input: its arguments, then the script the coin was locked to
        case postQuantum(inputScript: Data)
    }

    /// The transparent inputs of a raw transaction, nil when the bytes are not a transaction this reader knows.
    static func inputs(raw: Data) -> [Input]? {
        var reader = Reader(Data(raw))
        do {
            let header = try reader.uint32()
            let isOverwintered = header & 0x8000_0000 != 0
            let version = header & 0x7FFF_FFFF

            switch (version, isOverwintered) {
            case (1 ... 2, false):
                return try legacyInputs(&reader)
            case (3 ... 4, true):
                try reader.skip(4) // nVersionGroupId
                return try legacyInputs(&reader)
            case (5 ... 6, true):
                try reader.skip(16) // nVersionGroupId, nConsensusBranchId, lock_time, nExpiryHeight
                return try legacyInputs(&reader)
            case (7, true):
                try reader.skip(12) // nVersionGroupId, nConsensusBranchId, nExpiryHeight
                return try bundledInputs(&reader)
            default:
                return nil
            }
        } catch {
            return nil
        }
    }

    /// Up to version 6 every input carries its signature script in place.
    private static func legacyInputs(_ reader: inout Reader) throws -> [Input] {
        var inputs = [Input]()
        for _ in try 0 ..< reader.count() {
            try reader.skip(36) // prevout
            try inputs.append(.legacy(scriptSig: reader.bytes(reader.count())))
            try reader.skip(4) // nSequence
        }
        return inputs
    }

    /// Version 7 (ZIP 248) keeps what a transaction does and what authorizes it in separate bundles: the
    /// transparent bundle counts the inputs, its authorizing data holds one script per input, the ordinary
    /// inputs first.
    private static func bundledInputs(_ reader: inout Reader) throws -> [Input] {
        for _ in try 0 ..< reader.count() {
            try reader.skip(reader.compactSizeLength()) // bundleType
            try reader.skip(reader.compactSizeLength()) // bundleVariant
            try reader.skip(8) // value
        }
        let effecting = try transparentBundle(&reader)
        let authorizing = try transparentBundle(&reader)
        guard let effecting, let authorizing else {
            return []
        }

        var effect = Reader(effecting)
        let legacyCount = try effect.count()
        try effect.skip(legacyCount * 40) // prevout, nSequence
        for _ in try 0 ..< effect.count() {
            try effect.skip(8) // value
            try effect.skip(effect.count()) // scriptPubKey
        }
        let postQuantumCount = try effect.count()

        var auth = Reader(authorizing)
        var inputs = [Input]()
        for index in 0 ..< legacyCount + postQuantumCount {
            guard try auth.bytes(2) == sighashInfo else {
                throw ReadError.unknownFormat
            }
            let script = try auth.bytes(auth.count())
            inputs.append(index < legacyCount ? .legacy(scriptSig: script) : .postQuantum(inputScript: script))
        }
        return inputs
    }

    /// The data of the transparent bundle in a bundle map, nil when the map has none.
    private static func transparentBundle(_ reader: inout Reader) throws -> Data? {
        var found: Data?
        for _ in try 0 ..< reader.count() {
            let type = try reader.count()
            let variant = try reader.count()
            let data = try reader.bytes(reader.count())
            if type == transparentBundleType {
                guard variant == 0 else {
                    throw ReadError.unknownFormat
                }
                found = data
            }
        }
        return found
    }

    private static let transparentBundleType = 0
    /// The only signature-hash record the version 7 transparent bundle defines
    private static let sighashInfo = Data([0x01, 0x00])
}

// MARK: - Addresses

extension ZcashTransactionSenders {
    /// The address of a post-quantum input locked to one key: the last item of its script is the script the
    /// coin was locked to, and the address is the hash of that script (ZIP 273).
    static func postQuantumAddress(inputScript: Data, networkType: NetworkType) -> String? {
        guard let body = pushes(script: inputScript)?.last,
              body.count == 42, body.first == 0x28, body.last == 0xBA, // a 40-byte key, OP_CHECKPQSIG
              let commitment = blake2b(body, length: 32, personal: Data("ZcashIP273Script".utf8))
        else {
            return nil
        }

        let hrp = networkType == .mainnet ? "tu" : "tutest"
        // typecode 0x04, 33 bytes: the signature scheme (1, the only one) and the commitment
        let receiver = Data([0x04, 0x21, 0x01]) + commitment
        let padding = Data(hrp.utf8) + Data(count: 16 - hrp.utf8.count)
        guard let jumbled = f4Jumble(receiver + padding) else {
            return nil
        }
        return bech32m(hrp: hrp, data: jumbled)
    }

    /// The data items a script pushes, nil when it holds anything but pushes.
    static func pushes(script: Data) -> [Data]? {
        var reader = Reader(Data(script))
        var pushes = [Data]()
        do {
            while !reader.isAtEnd {
                let opcode = try reader.byte()
                let length: Int = switch opcode {
                case 0x00 ... 0x4B: Int(opcode)
                case 0x4C: try Int(reader.byte())
                case 0x4D: try Int(reader.uint16())
                case 0x4E: try Int(reader.uint32())
                default: throw ReadError.unknownFormat
                }
                try pushes.append(reader.bytes(length))
            }
        } catch {
            return nil
        }
        return pushes
    }
}

// MARK: - Unified address encoding (ZIP 316)

extension ZcashTransactionSenders {
    static func blake2b(_ data: Data, length: Int, personal: Data) -> Data? {
        guard personal.count == 16, (1 ... 64).contains(length) else {
            return nil
        }
        var output = [UInt8](repeating: 0, count: length)
        let input = [UInt8](data)
        let status = crypto_generichash_blake2b_salt_personal(
            &output, length, input, UInt64(input.count), nil, 0, nil, [UInt8](personal)
        )
        return status == 0 ? Data(output) : nil
    }

    /// The F4Jumble permutation every unified address goes through before its Bech32m encoding.
    static func f4Jumble(_ message: Data) -> Data? {
        let message = Data(message)
        guard (48 ... 4_194_368).contains(message.count) else {
            return nil
        }
        let leftLength = min(64, message.count / 2)
        let rightLength = message.count - leftLength

        func h(_ round: UInt8, _ input: Data) -> Data? {
            blake2b(input, length: leftLength, personal: Data("UA_F4Jumble_H".utf8) + Data([round, 0, 0]))
        }
        func g(_ round: UInt8, _ input: Data) -> Data? {
            var output = Data()
            var index: UInt16 = 0
            while output.count < rightLength {
                let personal = Data("UA_F4Jumble_G".utf8) + Data([round, UInt8(index & 0xFF), UInt8(index >> 8)])
                guard let block = blake2b(input, length: 64, personal: personal) else {
                    return nil
                }
                output += block
                index += 1
            }
            return output.prefix(rightLength)
        }
        func xor(_ lhs: Data, _ rhs: Data) -> Data {
            Data(zip(lhs, rhs).map { $0 ^ $1 })
        }

        let a = message.prefix(leftLength), b = message.suffix(rightLength)
        guard let g0 = g(0, a) else { return nil }
        let x = xor(b, g0)
        guard let h0 = h(0, x) else { return nil }
        let y = xor(a, h0)
        guard let g1 = g(1, y) else { return nil }
        let d = xor(x, g1)
        guard let h1 = h(1, d) else { return nil }
        let c = xor(y, h1)
        return c + d
    }

    static func bech32m(hrp: String, data: Data) -> String {
        let alphabet = Array("qpzry9x8gf2tvdw0s3jn54khce6mua7l")

        var values = [UInt8]()
        var accumulator = 0, bits = 0
        for byte in data {
            accumulator = (accumulator << 8) | Int(byte)
            bits += 8
            while bits >= 5 {
                bits -= 5
                values.append(UInt8((accumulator >> bits) & 31))
            }
        }
        if bits > 0 {
            values.append(UInt8((accumulator << (5 - bits)) & 31))
        }

        func polymod(_ values: [UInt8]) -> UInt32 {
            let generator: [UInt32] = [0x3B6A_57B2, 0x2650_8E6D, 0x1EA1_19FA, 0x3D42_33DD, 0x2A14_62B3]
            var checksum: UInt32 = 1
            for value in values {
                let top = checksum >> 25
                checksum = (checksum & 0x1FFFFFF) << 5 ^ UInt32(value)
                for (bit, term) in generator.enumerated() where (top >> UInt32(bit)) & 1 == 1 {
                    checksum ^= term
                }
            }
            return checksum
        }

        let hrpBytes = Array(hrp.utf8)
        let expanded = hrpBytes.map { $0 >> 5 } + [0] + hrpBytes.map { $0 & 31 }
        let mod = polymod(expanded + values + [UInt8](repeating: 0, count: 6)) ^ 0x2BC8_30A3
        let checksum = (0 ..< 6).map { UInt8((mod >> UInt32(5 * (5 - $0))) & 31) }

        return hrp + "1" + String((values + checksum).map { alphabet[Int($0)] })
    }
}

// MARK: - Reading

private enum ReadError: Error {
    case outOfBounds
    case unknownFormat
}

private struct Reader {
    private let data: Data
    private var offset = 0

    init(_ data: Data) {
        self.data = data
    }

    var isAtEnd: Bool {
        offset == data.count
    }

    mutating func bytes(_ count: Int) throws -> Data {
        guard count >= 0, count <= data.count - offset else {
            throw ReadError.outOfBounds
        }
        defer { offset += count }
        return Data(data[data.startIndex + offset ..< data.startIndex + offset + count])
    }

    mutating func skip(_ count: Int) throws {
        guard count >= 0, count <= data.count - offset else {
            throw ReadError.outOfBounds
        }
        offset += count
    }

    mutating func byte() throws -> UInt8 {
        try bytes(1)[0]
    }

    mutating func uint16() throws -> UInt16 {
        try bytes(2).reversed().reduce(0) { $0 << 8 | UInt16($1) }
    }

    mutating func uint32() throws -> UInt32 {
        try bytes(4).reversed().reduce(0) { $0 << 8 | UInt32($1) }
    }

    /// A compactSize count or length. Nothing in a transaction is longer than the transaction itself.
    mutating func count() throws -> Int {
        let first = try byte()
        let value: UInt64 = switch first {
        case 0xFD: try UInt64(uint16())
        case 0xFE: try UInt64(uint32())
        case 0xFF: try bytes(8).reversed().reduce(0) { $0 << 8 | UInt64($1) }
        default: UInt64(first)
        }
        guard value <= UInt64(data.count) else {
            throw ReadError.outOfBounds
        }
        return Int(value)
    }

    /// The length in bytes of the compactSize at the cursor, which stays where it is.
    func compactSizeLength() throws -> Int {
        guard offset < data.count else {
            throw ReadError.outOfBounds
        }
        switch data[data.startIndex + offset] {
        case 0xFD: return 3
        case 0xFE: return 5
        case 0xFF: return 9
        default: return 1
        }
    }
}
