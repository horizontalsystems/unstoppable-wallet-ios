import Foundation

public struct WCRequest {
    public let payload: WCRequestPayload
    let verdict: WCVerificationVerdict
    let dAppName: String
    var dAppUrl: String?
    var dAppIconUrl: String?

    public var isBlocked: Bool {
        if case .block = verdict {
            return true
        }
        return false
    }

    var isExpired: Bool {
        Self.isExpired(expiryTimestamp: payload.expiryTimestamp)
    }

    var expirationDate: Date? {
        payload.expiryTimestamp.map { Date(timeIntervalSince1970: TimeInterval($0)) }
    }

    static func isExpired(expiryTimestamp: UInt64?, now: Date = Date()) -> Bool {
        guard let expiryTimestamp else { return false }
        return now.timeIntervalSince1970 >= TimeInterval(expiryTimestamp)
    }

    public func checkExpiration() throws {
        guard !isExpired else { throw RequestError.expired }
    }

    enum RequestError: LocalizedError {
        case expired

        var errorDescription: String? {
            "wallet_connect.button.expired".localized
        }
    }
}
