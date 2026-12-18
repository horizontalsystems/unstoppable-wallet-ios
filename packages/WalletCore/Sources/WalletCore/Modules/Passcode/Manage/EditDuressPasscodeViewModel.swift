import Combine

class EditDuressPasscodeViewModel: SetPasscodeViewModel {
    override var title: String {
        "edit_duress_passcode.title".localized
    }

    override var passcodeDescription: String {
        "edit_duress_passcode.enter_new_passcode".localized
    }

    override var confirmDescription: String {
        "edit_duress_passcode.confirm_new_passcode".localized
    }

    override func isCurrent(passcode: String) -> Bool {
        passcodeManager.isValid(duressPasscode: passcode)
    }

    override func onEnter(passcode: String) {
        // A stale edit screen must not create a new PIN without reconciling account levels.
        guard passcodeManager.isDuressPasscodeSet else {
            finishSubject.send()
            HudHelper.instance.show(banner: .error(string: "alert.error".localized))
            return
        }

        do {
            try passcodeManager.set(duressPasscode: passcode)
            finishSubject.send()
            HudHelper.instance.show(banner: .updated)
        } catch {
            self.passcode = ""
            errorText = "alert.try_again".localized
            shakeTrigger += 1
        }
    }
}
