import Combine
import Foundation
import MarketKit

class AddressSecurityCheckViewModel: ObservableObject {
    private let securityManager = Core.shared.securityManager

    let token: Token
    let issueTypes: [AddressSecurityIssueType]
    private var cancellables = Set<AnyCancellable>()
    private var checkTasks = [Task<Void, Never>]()
    private var generation = 0

    @Published private(set) var checkStates = [AddressSecurityIssueType: CheckState]()

    @Published private(set) var state: State = .idle

    /// The phishing check runs for the token and is switched on
    @Published private(set) var isActive: Bool

    init(token: Token) {
        self.token = token
        issueTypes = AddressSecurityIssueType.issueTypes(token: token)
        isActive = Self.isActive(issueTypes: issueTypes, securityManager: securityManager)
        securityManager.$securityChecks
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &cancellables)
    }

    deinit {
        cancelChecks()
    }

    private func cancelChecks() {
        for task in checkTasks {
            task.cancel()
        }
        checkTasks = []
    }

    private static func isActive(issueTypes: [AddressSecurityIssueType], securityManager: SecurityManager) -> Bool {
        issueTypes.contains(.phishing) && securityManager.isCheckEnabled(.phishing)
    }

    private func sync() {
        cancelChecks()
        generation += 1
        isActive = Self.isActive(issueTypes: issueTypes, securityManager: securityManager)

        guard let address = currentAddress else {
            checkStates = [:]
            state = .idle
            return
        }

        var states = [AddressSecurityIssueType: CheckState]()
        var hasEnabledChecks = false

        for type in issueTypes {
            if securityManager.isCheckEnabled(type) {
                hasEnabledChecks = true
                states[type] = .checking
            } else {
                states[type] = .disabled
            }
        }

        checkStates = states

        if hasEnabledChecks {
            check(address: address)
        } else {
            state = .completed(address: address, detectedTypes: [], hasFailed: false)
        }
    }

    private func check(address: Address) {
        let enabledTypes = issueTypes.filter { securityManager.isCheckEnabled($0) }

        state = .checking

        let generation = generation

        checkTasks = enabledTypes.map { type in
            let checker = AddressSecurityCheckerFactory.addressSecurityChecker(type: type)

            return Task { [weak self, token] in
                let result: CheckState
                do {
                    let isClear = try await checker.isClear(address: address, token: token)
                    result = isClear ? .clear : .detected
                } catch {
                    result = .notAvailable
                }

                guard !Task.isCancelled else { return }

                await self?.applyResult(result, type: type, for: address, generation: generation)
            }
        }
    }

    @MainActor
    private func applyResult(_ result: CheckState, type: AddressSecurityIssueType, for address: Address, generation: Int) {
        guard generation == self.generation, currentAddress?.raw == address.raw, checkStates[type] == .checking else { return }

        checkStates[type] = result
        syncCompleted(address: address)
    }

    private func syncCompleted(address: Address) {
        for type in issueTypes {
            if checkStates[type] == .checking {
                return
            }
        }

        let detectedTypes = issueTypes.filter { checkStates[$0] == .detected }
        let hasFailed = issueTypes.contains { checkStates[$0] == .notAvailable }
        state = .completed(address: address, detectedTypes: detectedTypes, hasFailed: hasFailed)
    }

    private var currentAddress: Address?

    func check(address: Address?) {
        currentAddress = address
        sync()
    }
}

extension AddressSecurityCheckViewModel {
    enum State {
        case idle
        case checking
        /// `hasFailed`: a check could not be made, so no detected types does not mean a clear address
        case completed(address: Address, detectedTypes: [AddressSecurityIssueType], hasFailed: Bool)
    }

    enum CheckState {
        case checking
        case clear
        case detected
        case notAvailable
        case disabled
    }
}
