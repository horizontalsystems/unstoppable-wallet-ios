import Foundation

public struct WCRequest {
    public let payload: WCRequestPayload
    let verdict: WCVerificationVerdict
    let dAppName: String
    var dAppUrl: String?
    var dAppIconUrl: String?
    /// What every verifier returned; `verdict` is the worst of them.
    var verdicts = [WCVerificationVerdict]()

    public var isBlocked: Bool {
        if case .block = verdict {
            return true
        }
        return false
    }

    /// A block is shown alone. Otherwise every caution is, so one of them does not hide another.
    var cautionReasons: [WCVerdictReason] {
        guard case let .caution(worstReason) = verdict else {
            return []
        }

        return verdicts.reduce(into: [worstReason]) { reasons, verdict in
            if case let .caution(reason) = verdict, !reasons.contains(reason) {
                reasons.append(reason)
            }
        }
    }

    /// The warnings of the confirmation screens.
    var verdictCautions: [CautionNew] {
        switch verdict {
        case .pass: return []
        case .caution: return cautionReasons.map { CautionNew(text: $0.text, type: .warning) }
        case let .block(reason): return [CautionNew(text: reason.text, type: .error)]
        }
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
