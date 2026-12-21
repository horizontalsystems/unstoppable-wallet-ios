import Foundation

enum RestoreFileHelper {
    static func parse(url: URL, destination: BackupModule.Destination) throws -> BackupModule.NamedSource {
        let file = try FileManager.default.contentsOfFile(coordinatingAccessAt: url)
        let filename = NSString(string: url.lastPathComponent).deletingPathExtension

        guard let repair = try? JsonObjectKeyCheck.repair(file) else {
            throw ParseError.wrongFile
        }

        if let oneWallet = try? repair.decode(WalletBackup.self) {
            return .init(name: filename, source: .wallet(oneWallet), origin: destination)
        }

        if let oneWalletV2 = try? repair.decode(CloudRestoreBackupListModule.RestoredBackup.self) {
            return .init(name: oneWalletV2.name, source: .wallet(oneWalletV2.walletBackup), origin: destination)
        }

        if let fullBackup = try? repair.decode(FullBackup.self) {
            return .init(name: filename, source: .full(fullBackup), origin: destination)
        }

        throw ParseError.wrongFile
    }

    static func resolve(name: String, elements: [String], checkRaw: Bool = false, style: String = "%d") -> String {
        let name: (String?) -> String = { [name, $0].compactMap { $0 }.joined(separator: " ") }

        if checkRaw {
            if !elements.contains(where: { $0.lowercased() == name(nil).lowercased() }) {
                return name(nil)
            }
        }

        for i in 1 ..< elements.count + 1 {
            let newName = name(style.localized(i))
            if !elements.contains(where: { $0.lowercased() == newName.lowercased() }) {
                return newName
            }
        }
        return name(style.localized(elements.count + 1))
    }
}

extension RestoreFileHelper {
    enum ParseError: Error {
        case wrongFile
    }
}
