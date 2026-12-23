import Foundation
import Testing
@testable import WalletZcash
import ZODLSwiftWalletSDK

/// The sender of a received transaction is read from its raw bytes. The vectors are the inputs of testnet
/// transactions: a pay-to-public-key-hash spend and a post-quantum spend of coins at known addresses.
struct ZcashTransactionSendersTests {
    private static let transparentAddress = "tmLmWrGmJogNZa9dtZYedqrVwupVQsvWEfm"
    private static let postQuantumAddress = "tutest18a2d7rl88k93kkqjpqqp5smq8mksxxx3uvz762ad5y7pzxs2f0rq5l6xc0jkgjdg9aleq5cczf38rutycv8ev8s6"

    /// A signature and the public key of `transparentAddress`
    private static let scriptSig = "483045022100ce419d5b40b3e477a45cc7f6e68fc19bcb40d89fdeec0099cd9fb7b99e273c1a02205e78e902e79a5ce53e6748a022ae43d9997e26b6169547526d9b7994d8d87fd5012103c9511f075e85c9c27e814ae8691f7b6457c1193618b153c761a7f8ea4aaa4db6"
    /// The script the coins at `postQuantumAddress` are locked to: a 40-byte key and OP_CHECKPQSIG
    private static let body = "287cd12e8d62592e6d01e4e332554b9f95e005010cb721bcbc26065e397a9ff0e5bfd260ce841518e9ba"

    private static let prevout = "f2851e0c30fa40e0bad3a35c0745064d39a675b619ccfcc63c671db4f3722d0f00000000"
    private static let v7Header = "0700008020a387879230e14200000000"

    /// A version 6 transaction up to the end of its one transparent input, as it is on the chain
    private static var v6: String {
        "0600008098b684d89230e1420000000062c2480001" + prevout + "6b" + scriptSig + "ffffffff"
    }

    /// A version 7 transaction of one transparent bundle
    private static func v7(effecting: String, authorizing: String?) -> String {
        func bundle(_ data: String) -> String {
            "0000" + compactSize(data.count / 2) + data
        }
        return v7Header + "00" + "01" + bundle(effecting) + (authorizing.map { "01" + bundle($0) } ?? "00")
    }

    private static func compactSize(_ value: Int) -> String {
        value < 0xFD ? String(format: "%02x", value) : "fd" + String(format: "%02x%02x", value & 0xFF, value >> 8)
    }

    /// A post-quantum input script: a stand-in for the 7,812-byte signature, then the body
    private static var inputScript: String {
        let signature = String(repeating: "ab", count: 300)
        return "4d2c01" + signature + "2a" + body
    }

    private static var v7PostQuantum: String {
        v7(
            effecting: "00" + "00" + "01" + prevout + "ffffffff" + "00" + "00000000",
            authorizing: "0100" + compactSize(inputScript.count / 2) + inputScript
        )
    }

    private static var v7Legacy: String {
        v7(
            effecting: "01" + prevout + "ffffffff" + "00" + "00" + "00" + "00000000",
            authorizing: "0100" + "6b" + scriptSig
        )
    }

    private static func senders(_ hex: String, network: NetworkType = .testnet) -> [String] {
        ZcashTransactionSenders.addresses(raw: Data(hex: hex), networkType: network)
    }

    @Test func aPublicKeyHashInputNamesItsAddress() {
        #expect(Self.senders(Self.v6) == [Self.transparentAddress])
    }

    @Test func aVersion7PublicKeyHashInputNamesItsAddress() {
        #expect(Self.senders(Self.v7Legacy) == [Self.transparentAddress])
    }

    @Test func aPostQuantumInputNamesItsAddress() {
        #expect(Self.senders(Self.v7PostQuantum) == [Self.postQuantumAddress])
    }

    @Test func inputsOfOneAddressNameItOnce() {
        let twoInputs = Self.v7(
            effecting: "00" + "00" + "02" + Self.prevout + "ffffffff" + Self.prevout + "ffffffff" + "00" + "00000000",
            authorizing: String(repeating: "0100" + Self.compactSize(Self.inputScript.count / 2) + Self.inputScript, count: 2)
        )

        #expect(Self.senders(twoInputs) == [Self.postQuantumAddress])
    }

    @Test func ordinaryInputsComeBeforePostQuantumOnes() {
        let mixed = Self.v7(
            effecting: "01" + Self.prevout + "ffffffff" + "00" + "01" + Self.prevout + "ffffffff" + "00" + "00000000",
            authorizing: "0100" + "6b" + Self.scriptSig + "0100" + Self.compactSize(Self.inputScript.count / 2) + Self.inputScript
        )

        #expect(Self.senders(mixed) == [Self.transparentAddress, Self.postQuantumAddress])
    }

    @Test func theAddressFollowsTheNetwork() {
        let mainnet = Self.senders(Self.v7PostQuantum, network: .mainnet)

        #expect(mainnet.count == 1)
        #expect(mainnet.first?.hasPrefix("tu1") == true)
        #expect(Self.senders(Self.v6, network: .mainnet).first?.hasPrefix("t1") == true)
    }

    @Test func aTransactionOfShieldedFundsOnlyHasNoSender() {
        // no transparent bundle: one Ironwood bundle in each map
        let shielded = Self.v7Header + "00" + "01" + "040002abcd" + "01" + "040001ef"

        #expect(Self.senders(shielded).isEmpty)
    }

    @Test func aTransactionWithoutInputsHasNoSender() {
        let outputsOnly = Self.v7(effecting: "00" + "00" + "00" + "00" + "00000000", authorizing: nil)

        #expect(Self.senders(outputsOnly).isEmpty)
    }

    @Test func aScriptThatIsNotASignatureAndAKeyNamesNoAddress() {
        // a pay-to-script-hash spend: an empty item, a signature and a redeem script
        let scriptSig = "00" + "483045022100ce419d5b40b3e477a45cc7f6e68fc19bcb40d89fdeec0099cd9fb7b99e273c1a02205e78e902e79a5ce53e6748a022ae43d9997e26b6169547526d9b7994d8d87fd501" + "0151"
        let payToScriptHash = "0600008098b684d89230e1420000000062c2480001" + Self.prevout + Self.compactSize(scriptSig.count / 2) + scriptSig + "ffffffff"

        #expect(Self.senders(payToScriptHash).isEmpty)
    }

    @Test func aPostQuantumScriptOfAnotherShapeNamesNoAddress() {
        let script = "02abab" + "03" + "5151ba"
        let other = Self.v7(
            effecting: "00" + "00" + "01" + Self.prevout + "ffffffff" + "00" + "00000000",
            authorizing: "0100" + Self.compactSize(script.count / 2) + script
        )

        #expect(Self.senders(other).isEmpty)
    }

    @Test func bytesThatAreNotATransactionHaveNoSender() {
        #expect(Self.senders("").isEmpty)
        #expect(Self.senders("deadbeef").isEmpty)
        #expect(Self.senders(String(Self.v6.dropLast(20))).isEmpty)
        #expect(Self.senders(String(Self.v7PostQuantum.dropLast(20))).isEmpty)
        // an unknown signature-hash record
        #expect(Self.senders(Self.v7PostQuantum.replacingOccurrences(of: "0100fd", with: "0200fd")).isEmpty)
        // a transaction version this reader does not know
        #expect(Self.senders("08" + Self.v7PostQuantum.dropFirst(2)).isEmpty)
    }
}

private extension Data {
    init(hex: String) {
        var data = Data()
        var index = hex.startIndex
        while let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) {
            if let byte = UInt8(hex[index ..< next], radix: 16) {
                data.append(byte)
            }
            index = next
        }
        self = data
    }
}
