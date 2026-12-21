public protocol IWCVerifier: AnyObject {
    func handles(_ context: WCVerificationContext) -> Bool
    func verify(_ context: WCVerificationContext) -> WCVerificationVerdict
}

class WCVerifierRegistry {
    private var verifiers = [IWCVerifier]()

    func register(_ verifier: IWCVerifier) {
        verifiers.append(verifier)
    }

    func verify(_ context: WCVerificationContext) -> WCVerificationVerdict {
        WCVerificationVerdict.worst(verdicts(context))
    }

    /// The verdicts of all verifiers that handle the request, in the order of registration.
    func verdicts(_ context: WCVerificationContext) -> [WCVerificationVerdict] {
        verifiers
            .filter { $0.handles(context) }
            .map { $0.verify(context) }
    }
}
