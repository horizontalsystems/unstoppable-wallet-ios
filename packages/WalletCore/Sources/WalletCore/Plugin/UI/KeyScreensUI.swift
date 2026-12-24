import Foundation

/// Supplies the rows of the Private Keys and Public Keys screens for a plugin's blockchains.
public protocol KeyScreensUI: ChainUI {
    /// The rows the Private Keys screen shows for the account, placed among the built-in rows by their `placement`,
    /// in plugin order. The only host hook for secret material: the screen opens behind the private-key unlock gate.
    func privateKeyItems(account: Account) -> [KeyScreenItem]
    /// The rows the Public Keys screen shows for the account, placed among the built-in rows by their `placement`, in
    /// plugin order. The screen opens outside the private-key unlock gate, so these rows and their screens never show
    /// secret material; secrets belong in `privateKeyItems(account:)`.
    func publicKeyItems(account: Account) -> [KeyScreenItem]
}

public extension KeyScreensUI {
    func privateKeyItems(account _: Account) -> [KeyScreenItem] {
        []
    }

    func publicKeyItems(account _: Account) -> [KeyScreenItem] {
        []
    }
}
