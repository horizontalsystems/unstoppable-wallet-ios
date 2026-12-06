#if !canImport(MoneroKit)
    // MoneroKit has no Mac Catalyst build, so the Mac app leaves Monero out. The Monero node list
    // is still part of settings and backups, so these copies of MoneroKit's plain node types keep it
    // compiling; nothing connects to a node and pinging finds none. The restore screen still asks
    // whether a word is a Monero one: on Mac none is, so only BIP39 phrases restore.
    import Foundation

    public struct Node {
        public let url: URL
        public let isTrusted: Bool
        public let login: String?
        public let password: String?

        public init(url: URL, isTrusted: Bool, login: String? = nil, password: String? = nil) {
            self.url = url
            self.isTrusted = isTrusted
            self.login = login
            self.password = password
        }
    }

    public struct NodePingResult {
        public static let pingGood: TimeInterval = 0.333
        public static let pingMedium: TimeInterval = 0.667

        public let node: Node
        public let responseTime: TimeInterval?
        public let height: UInt64
        public let majorVersion: Int
        public let isValid: Bool
    }

    enum NodePinger {
        static func ping(nodes _: [Node], timeout _: TimeInterval = 5) async -> [NodePingResult] {
            []
        }
    }

    enum MoneroMnemonic {
        static let wordCount = 25

        struct UnavailableError: Error {}

        static func isValid(word _: String, partial _: Bool = false) -> Bool {
            false
        }

        static func suggestions(prefix _: String) -> [String] {
            []
        }

        static func validateChecksum(words _: [String]) throws {
            throw UnavailableError()
        }
    }
#endif
