import SwiftUI

/// Supplies the send settings screens of a plugin's pre-send handlers.
public protocol PreSendSettingsUI: ChainUI {
    /// The settings screen of `handler`; nil when `handler` is not one of the plugin's. It calls `onChangeSettings`
    /// after each change. It is the only source of the screen: a handler has none of its own.
    ///
    /// Called on the main thread, possibly only to test whether a screen exists (see
    /// `hasPreSendSettingsView(handler:)`): build the view only, create its state lazily (`@StateObject`), and cause no
    /// side effect.
    func preSendSettingsView(handler: IPreSendHandler, onChangeSettings: @escaping () -> Void) -> AnyView?
    /// Whether `preSendSettingsView(handler:onChangeSettings:)` returns a screen for `handler`. Called on the main
    /// thread. The default builds the view and checks it; override it when building is not cheap.
    func hasPreSendSettingsView(handler: IPreSendHandler) -> Bool
}

public extension PreSendSettingsUI {
    func hasPreSendSettingsView(handler: IPreSendHandler) -> Bool {
        preSendSettingsView(handler: handler, onChangeSettings: {}) != nil
    }
}
