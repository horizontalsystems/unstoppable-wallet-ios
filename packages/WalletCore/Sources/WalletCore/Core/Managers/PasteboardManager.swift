
import UIKit

class PasteboardManager {
    var value: String? {
        UIPasteboard.general.string
    }

    func set(value: String) {
        UIPasteboard.general.string = value
    }
}

public enum CopyHelper {
    public static func copy(value: String, expiration: TimeInterval?) {
        if let expiration {
            UIPasteboard.general.setItems(
                [["public.utf8-plain-text": value]],
                options: [.expirationDate: Date().addingTimeInterval(expiration)]
            )
        } else {
            UIPasteboard.general.string = value
        }
    }

    public static func copyAndNotify(value: String, expiration: TimeInterval? = nil) {
        copy(value: value, expiration: expiration)
        HudHelper.instance.show(banner: .copied)
    }
}
