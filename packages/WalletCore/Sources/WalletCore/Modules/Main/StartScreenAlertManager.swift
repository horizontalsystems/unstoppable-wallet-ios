import Combine
import Foundation

class StartScreenAlertManager {
    private var cancellables = Set<AnyCancellable>()

    /// Ids of the records in the lost-accounts notice on screen; `nil` while none is presented. Main thread only
    private var presentedLostRecordIds: Set<String>?

    let accountManager: AccountManager
    let jailbreakService: JailbreakService
    let lockManager: LockManager
    let releaseNotesService: ReleaseNotesService
    let deeplinkManager: DeepLinkManager
    let deeplinkStorage: DeeplinkStorage

    init(accountManager: AccountManager, lockManager: LockManager, jailbreakService: JailbreakService, releaseNotesService: ReleaseNotesService, deeplinkManager: DeepLinkManager, deeplinkStorage: DeeplinkStorage) {
        self.accountManager = accountManager
        self.lockManager = lockManager
        self.jailbreakService = jailbreakService
        self.releaseNotesService = releaseNotesService
        self.deeplinkManager = deeplinkManager
        self.deeplinkStorage = deeplinkStorage

        lockManager.$isLocked
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.handleNextAlert() }
            .store(in: &cancellables)

        accountManager.$lostAccountRecords
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.handleNextAlert() }
            .store(in: &cancellables)

        deeplinkStorage.$deepLinkUrl
            .receive(on: DispatchQueue.main)
            .sink { [weak self] deeplinkUrl in
                guard deeplinkUrl != nil else {
                    return
                }

                self?.handleNextAlert()
            }
            .store(in: &cancellables)

        handleNextAlert()
    }

    func handleNextAlert() {
        guard !lockManager.isLocked else {
            return
        }

        if let releaseNotesUrl = releaseNotesService.releaseNotesUrl {
            Coordinator.shared.present { isPresented in
                ReleaseNotesView(url: releaseNotesUrl, isPresented: isPresented)
            } onDismiss: { [weak self] in
                self?.handleNextAlert()
            }
        } else if let records = accountManager.lostAccountRecords {
            // records found lost while a notice is open are shown by the next notice, after this one is dismissed
            guard presentedLostRecordIds == nil else {
                return
            }

            let recordIds = Set(records.map(\.id))
            presentedLostRecordIds = recordIds

            Coordinator.shared.present(type: .bottomSheet) { isPresented in
                AccountsLostView(records: records, isPresented: isPresented)
            } onDismiss: { [weak self] in
                self?.presentedLostRecordIds = nil
                // publishes the remaining records, or `nil`: that emission calls `handleNextAlert()` again
                self?.accountManager.acknowledgeLost(recordIds: recordIds)
            }
        } else if jailbreakService.needToShowAlert {
            Coordinator.shared.present { isPresented in
                JailbreakView(isPresented: isPresented)
            } onDismiss: { [weak self] in
                self?.handleNextAlert()
            }

            jailbreakService.setAlertShown()
        } else if let deeplinkUrl = deeplinkStorage.deepLinkUrl {
            deeplinkManager.handle(url: deeplinkUrl)

            deeplinkStorage.deepLinkUrl = nil
        }
    }
}
