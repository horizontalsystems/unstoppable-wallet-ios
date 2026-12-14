import SwiftUI

public struct AppView: View {
    @StateObject var viewModel = AppViewModel()

    public init() {}

    public var body: some View {
        Group {
            if viewModel.passcodeUnreadable {
                // fail closed: the app PIN (or its lockout counters) cannot be read, so nothing behind it is reachable
                NoPasscodeView(mode: .cannotReadPasscode)
            } else {
                switch viewModel.passcodeLockState {
                case .passcodeSet:
                    ZStack {
                        MainView()
                            .modifier(CoordinatorViewModifier())

                        if viewModel.introVisible {
                            WelcomeScreenView(onFinish: { viewModel.handleIntroFinish() })
                        }
                    }
                case .passcodeNotSet:
                    NoPasscodeView(mode: .noPasscode)
                case .unknown:
                    NoPasscodeView(mode: .cannotCheckPasscode)
                }
            }
        }
        .id(viewModel.brandColor)
        .onOpenURL(perform: { (url: URL) in
            Core.instance?.appManager.didReceive(url: url)
        })
        .preferredColorScheme(viewModel.themeMode.colorScheme)
    }
}
