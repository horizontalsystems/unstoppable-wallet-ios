import SwiftUI

public enum CautionState: Equatable {
    case none
    case caution(Caution)

    public var caution: Caution? {
        switch self {
        case let .caution(caution): return caution
        default: return nil
        }
    }
}

enum TitledCautionState: Equatable {
    case none
    case caution(TitledCaution)

    var caution: TitledCaution? {
        switch self {
        case let .caution(caution): return caution
        default: return nil
        }
    }
}

public enum FieldCautionState: Equatable {
    case none
    case caution(CautionType)
}

public struct Caution: Equatable, Hashable {
    public let text: String
    public let type: CautionType

    public init(text: String, type: CautionType) {
        self.text = text
        self.type = type
    }

    func cautionNew(title: String? = nil) -> CautionNew {
        .init(title: title, text: text, type: type)
    }
}

public enum CautionType: Equatable, Hashable, Sendable {
    case error
    case warning
    case regular

    var labelColor: UIColor {
        switch self {
        case .error: return .themeLucian
        case .warning: return .themeJacob
        case .regular: return .themeGray
        }
    }

    var colorStyle: ColorStyle {
        switch self {
        case .error: return .red
        case .warning: return .warning
        case .regular: return .secondary
        }
    }

    public static func == (lhs: CautionType, rhs: CautionType) -> Bool {
        switch (lhs, rhs) {
        case (.error, .error), (.warning, .warning), (.regular, .regular): return true
        default: return false
        }
    }
}

class TitledCaution: Equatable {
    let title: String
    let text: String
    let type: CautionType

    init(title: String, text: String, type: CautionType) {
        self.title = title
        self.text = text
        self.type = type
    }

    static func == (lhs: TitledCaution, rhs: TitledCaution) -> Bool {
        lhs.title == rhs.title &&
            lhs.text == rhs.text &&
            lhs.type == rhs.type
    }
}

class CancellableTitledCaution: TitledCaution {
    let cancellable: Bool

    init(title: String, text: String, type: CautionType, cancellable: Bool) {
        self.cancellable = cancellable

        super.init(title: title, text: text, type: type)
    }
}

public struct CautionNew: Equatable, Hashable {
    public let title: String?
    public let text: String
    public let type: CautionType

    public init(title: String? = nil, text: String, type: CautionType) {
        self.title = title
        self.text = text
        self.type = type
    }

    /// A plugin's caution, in the host's words.
    public init(_ kind: CautionKind) {
        self = kind.cautionNew
    }

    /// A plugin's rejection of a recipient address, in the host's words.
    public init(_ issue: AddressValidationIssue) {
        self = issue.cautionNew
    }

    /// An error of a kit in the host's words, titled when the host has a title for it (such as "Time Lock").
    public init(convertedError error: Error) {
        self.init(title: error.title, text: error.convertedError.localizedDescription, type: .error)
    }
}
