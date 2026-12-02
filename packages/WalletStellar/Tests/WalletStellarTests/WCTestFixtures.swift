import WalletConnectSign
import WalletConnectUtils

/// The parts of the app tests' WalletConnect fixtures the Stellar suites use.
enum WCTestFixtures {
    static let topic = "aa686b420fd4a0091c750575b8888c68405159ac0bb220fb34b334f48f9f2d3f"

    static func request(method: String = "eth_sendTransaction", chainId: String = "eip155:1", params: AnyCodable = AnyCodable([String]())) throws -> Request {
        try Request(topic: topic, method: method, params: params, chainId: Blockchain(chainId)!)
    }
}
