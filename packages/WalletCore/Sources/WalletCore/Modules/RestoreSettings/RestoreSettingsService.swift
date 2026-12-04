import Combine
import MarketKit

public class RestoreSettingsService {
    private let manager: RestoreSettingsManager

    private let approveSettingsSubject = PassthroughSubject<TokenWithSettings, Never>()
    private let rejectApproveSettingsSubject = PassthroughSubject<Token, Never>()
    private let requestSubject = PassthroughSubject<Request, Never>()

    public init(manager: RestoreSettingsManager) {
        self.manager = manager
    }
}

extension RestoreSettingsService {
    var approveSettingsPublisher: AnyPublisher<TokenWithSettings, Never> {
        approveSettingsSubject.eraseToAnyPublisher()
    }

    var rejectApproveSettingsPublisher: AnyPublisher<Token, Never> {
        rejectApproveSettingsSubject.eraseToAnyPublisher()
    }

    var requestPublisher: AnyPublisher<Request, Never> {
        requestSubject.eraseToAnyPublisher()
    }

    func approveSettings(token: Token, account: Account? = nil) {
        let blockchainType = token.blockchainType

        if let account, case .created = account.origin {
            var settings = RestoreSettings()

            for type in blockchainType.restoreSettingTypes {
                settings[type] = type.createdAccountValue(blockchainType: blockchainType)
            }

            approveSettingsSubject.send(TokenWithSettings(token: token, settings: settings))
            return
        }

        let existingSettings = account.map { manager.settings(accountId: $0.id, blockchainType: blockchainType) } ?? [:]
        let missing = blockchainType.restoreSettingTypes.contains { existingSettings[$0] == nil }

        if missing, let handler = RestoreSettingsHandlerFactory.handler(blockchainType: blockchainType, accountType: account?.type) {
            requestSubject.send(Request(token: token, handler: handler))
            return
        }

        approveSettingsSubject.send(TokenWithSettings(token: token, settings: [:]))
    }

    func save(settings: RestoreSettings, account: Account, blockchainType: BlockchainType) {
        manager.save(settings: settings, account: account, blockchainType: blockchainType)
    }

    func enter(settings: RestoreSettings, token: Token) {
        approveSettingsSubject.send(TokenWithSettings(token: token, settings: settings))
    }

    func cancel(token: Token) {
        rejectApproveSettingsSubject.send(token)
    }

    public func settings(accountId: String, blockchainType: BlockchainType) -> RestoreSettings {
        manager.settings(accountId: accountId, blockchainType: blockchainType)
    }

    public func set(birthdayHeight: String, account: Account, blokcchainType: BlockchainType) {
        var settings = RestoreSettings()
        settings[.birthdayHeight] = birthdayHeight
        save(settings: settings, account: account, blockchainType: blokcchainType)
    }
}

extension RestoreSettingsService {
    struct TokenWithSettings {
        let token: Token
        let settings: RestoreSettings
    }

    struct Request {
        let token: Token
        let handler: IRestoreSettingsHandler
    }
}
