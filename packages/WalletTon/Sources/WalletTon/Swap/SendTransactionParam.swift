import Foundation
import TonSwift
import WalletCore

/// A transaction built by the swap backend: the messages to sign and send, as the backend's JSON gives them.
struct SendTransactionParam: Decodable {
    /// The TON network ids of the JSON; any other value fails the decoding.
    enum Network: Int16 {
        case mainnet = -239
        case testnet = -3
    }

    let messages: [Message]
    let validUntil: TimeInterval?
    /// Checked only while decoding: the `from` (or else `source`) key must be present and parse as an address. Not read
    /// afterwards; in particular it is not compared with the address of the signing wallet.
    let from: TonSwift.Address?
    /// Checked only while decoding: it must be mainnet or testnet. Not read afterwards; in particular it is not compared
    /// with the network the wallet is configured for.
    let network: Network

    enum CodingKeys: String, CodingKey {
        case messages
        case validUntil = "valid_until"
        case from
        case source
        case network
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        messages = try container.decode([Message].self, forKey: .messages)
        if container.contains(.validUntil) {
            validUntil = try container.decode(TimeInterval.self, forKey: .validUntil)
        } else {
            validUntil = nil
        }

        if let fromValue = try? container.decode(String.self, forKey: .from) {
            from = try TonSwift.Address.parse(fromValue)
        } else {
            from = try TonSwift.Address.parse(container.decode(String.self, forKey: .source))
        }

        let rawNetwork = try container.decode(String.self, forKey: .network)

        guard let intNetwork = Int16(rawNetwork), let network = Network(rawValue: intNetwork) else {
            throw AppError.unknownError
        }

        self.network = network
    }

    struct Message: Decodable {
        let address: TonSwift.Address
        let bounceable: Bool?
        let amount: Int64
        let stateInit: String?
        let payload: String?

        enum CodingKeys: String, CodingKey {
            case address
            case amount
            case stateInit
            case payload
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let containerAddress = try container.decode(String.self, forKey: .address)
            address = try TonSwift.Address.parse(containerAddress)
            bounceable = (try? FriendlyAddress(string: containerAddress)).map(\.isBounceable)
            amount = try Int64(container.decode(String.self, forKey: .amount)) ?? 0
            stateInit = try container.decodeIfPresent(String.self, forKey: .stateInit)
            payload = try container.decodeIfPresent(String.self, forKey: .payload)
        }
    }
}
