import BigInt
import EvmKit
import Foundation
import HsExtensions

/// EIP-2612 Permit and Permit2 PermitSingle with an unlimited amount: nothing hits the chain now, so warn loudly
class WCEvmPermitVerifier: IWCVerifier {
    static let permit2Contract = "0x000000000022D473030F116dDEE9F6B43aC78BA3"
    private static let permit2ContractRaw = permit2Contract.hs.hexData
    /// From half of the type's range: an amount that no token supply reaches is unlimited, not only the exact maximum.
    private static let unlimitedUint256 = BigUInt(2).power(255)
    private static let unlimitedUint160 = BigUInt(2).power(159)

    func handles(_ context: WCVerificationContext) -> Bool {
        (context.payload as? WCEvmSignMessagePayload)?.typedData != nil
    }

    func verify(_ context: WCVerificationContext) -> WCVerificationVerdict {
        guard let payload = context.payload as? WCEvmSignMessagePayload, let typedData = payload.typedData,
              let message = typedData.message.objectValue
        else {
            return .pass
        }

        switch typedData.primaryType {
        case "Permit":
            guard let spender = message["spender"]?.stringValue, let value = Self.amount(message["value"]) else { return .pass }
            return value >= Self.unlimitedUint256 ? .caution(reason: .permitUnlimitedAllowance(spender: spender)) : .pass

        case "PermitSingle":
            // Compared as bytes, which are what is signed: the address may have no `0x` and any letter case. `Address(hex:)`
            // would reject such a string.
            guard let contract = payload.typedDataDomain?.verifyingContract?.hs.hexData, contract == Self.permit2ContractRaw,
                  let spender = message["spender"]?.stringValue,
                  let amount = Self.amount(message["details"]?.objectValue?["amount"])
            else { return .pass }
            return amount >= Self.unlimitedUint160 ? .caution(reason: .permitUnlimitedAllowance(spender: spender)) : .pass

        default:
            return .pass
        }
    }

    /// Parsed as EvmKit's `EIP712TypedData` encodes a `uint`, so the amount checked is the amount signed: a JSON number, a
    /// decimal string of digits only, or a hexadecimal one with `0x`.
    static func amount(_ json: JSON?) -> BigUInt? {
        if let number = json?.doubleValue {
            return BigUInt(exactly: number)
        }
        guard let string = json?.stringValue else {
            return nil
        }

        if string.hasPrefix("0x") {
            let digits = string.dropFirst(2)

            guard digits.utf8.allSatisfy(Self.isHexDigit) else {
                return nil
            }

            return BigUInt(digits, radix: 16)
        }

        guard string.utf8.allSatisfy({ UInt8(ascii: "0") ... UInt8(ascii: "9") ~= $0 }) else {
            return nil
        }

        return BigUInt(string)
    }

    private static func isHexDigit(_ byte: UInt8) -> Bool {
        UInt8(ascii: "0") ... UInt8(ascii: "9") ~= byte || UInt8(ascii: "a") ... UInt8(ascii: "f") ~= byte || UInt8(ascii: "A") ... UInt8(ascii: "F") ~= byte
    }
}
