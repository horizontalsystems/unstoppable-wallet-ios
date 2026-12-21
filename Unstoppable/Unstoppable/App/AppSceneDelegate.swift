import Foundation
import SwiftUI
import WalletCore

class AppSceneDelegate: NSObject, UIWindowSceneDelegate {
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    func scene(_ scene: UIScene, willConnectTo _: UISceneSession, options _: UIScene.ConnectionOptions) {
        guard let core = Core.instance, let windowScene = scene as? UIWindowScene else { return }

        core.coverManager.windowScene = windowScene
        core.lockManager.windowScene = windowScene
    }

    func sceneDidEnterBackground(_: UIScene) {
        guard let core = Core.instance else { return }
        core.appManager.didEnterBackground()

        backgroundTask = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(self.backgroundTask)
            self.backgroundTask = UIBackgroundTaskIdentifier.invalid
        }
    }

    func sceneWillEnterForeground(_: UIScene) {
        Core.instance?.appManager.willEnterForeground()

        if backgroundTask != UIBackgroundTaskIdentifier.invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = UIBackgroundTaskIdentifier.invalid
        }
    }

    func sceneDidBecomeActive(_: UIScene) {
        Core.instance?.appManager.didBecomeActive()
    }

    func sceneWillResignActive(_: UIScene) {
        Core.instance?.appManager.willResignActive()
    }
}
