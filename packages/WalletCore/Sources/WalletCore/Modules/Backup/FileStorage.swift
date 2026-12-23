import Alamofire
import Foundation
import HsToolKit
import RxRelay
import RxSwift

class FileStorage {
    private let logger: Logger?

    init(logger: Logger? = nil) {
        self.logger = logger
    }

    func prepareUbiquitousItem(url: URL, filename: String) throws {
        let fileUrl = url.appendingPathComponent(filename)

        try FileManager.default.startDownloadingUbiquitousItem(at: fileUrl)
    }

    func fileList(url: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: url.path)
    }

    func read(directoryUrl: URL, filename: String) throws -> Data {
        let fileUrl = directoryUrl.appendingPathComponent(filename)

        logger?.debug("=> FDStorage =>: Start reading file : \(fileUrl.path)")
        return try FileManager.default.contentsOfFile(coordinatingAccessAt: fileUrl)
    }

    /// Under the write coordination, which can wait for other readers and writers, `isAllowed` may still refuse.
    /// Returns whether the file was written.
    @discardableResult func write(directoryUrl: URL, filename: String, data: Data, isAllowed: () -> Bool = { true }) throws -> Bool {
        let fileUrl = directoryUrl.appendingPathComponent(filename)

        if !FileManager.default.fileExists(atPath: directoryUrl.path, isDirectory: nil) {
            try FileManager.default.createDirectory(coordinatingAccessAt: directoryUrl, withIntermediateDirectories: false)
        }

        var isWritten = false
        try FileManager.default.updateFile(coordinatingAccessTo: fileUrl) { url in
            guard isAllowed() else { return }
            try data.write(to: url)
            isWritten = true
        }
        logger?.debug("=> FDStorage =>: Finish saving file : \(fileUrl.path), written: \(isWritten)")
        return isWritten
    }

    /// Writes a file that must not exist yet. Under the write coordination, `isTaken` sees every name in the directory
    /// and may refuse; the write itself then fails rather than replace a file that appeared in the meantime.
    func writeNew(directoryUrl: URL, filename: String, data: Data, isTaken: ([String]) -> Bool) throws {
        let fileUrl = directoryUrl.appendingPathComponent(filename)

        if !FileManager.default.fileExists(atPath: directoryUrl.path, isDirectory: nil) {
            try FileManager.default.createDirectory(coordinatingAccessAt: directoryUrl, withIntermediateDirectories: false)
        }

        try FileManager.default.updateFile(coordinatingAccessTo: fileUrl) { url in
            if try isTaken(fileList(url: directoryUrl)) {
                throw StorageError.fileExists
            }

            do {
                try data.write(to: url, options: .withoutOverwriting)
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                throw StorageError.fileExists
            }
        }
        logger?.debug("=> FDStorage =>: Finish saving new file : \(fileUrl.path)")
    }

    func deleteFile(url: URL?) throws {
        logger?.debug("=> FDStorage =>: Try to delete file")
        guard let url,
              (try? FileManager.default.fileExists(coordinatingAccessAt: url).exists) ?? false
        else {
            logger?.debug("=> FDStorage =>: Can't find file! no need to remove")
            return
        }

        try FileManager.default.removeItem(coordinatingAccessAt: url)
        logger?.debug("=> FDStorage =>: File deleted!")
    }

    /// Deletes the file only if its current contents still pass `matches`, read under the same coordinated write as the removal.
    /// A confirmed absence counts as deleted; a file that can't be read, or whose contents changed, is refused.
    func deleteFile(url: URL, ifContents matches: (Data) -> Bool) throws {
        logger?.debug("=> FDStorage =>: Try to delete file if unchanged")
        try FileManager.default.removeItem(coordinatingAccessAt: url) { url in
            // only a confirmed absence counts as already deleted: any other read error refuses the delete
            let data: Data
            do {
                data = try Data(contentsOf: url)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                logger?.debug("=> FDStorage =>: Can't find file! no need to remove")
                return false
            }

            guard matches(data) else {
                throw StorageError.fileChanged
            }

            return true
        }
        logger?.debug("=> FDStorage =>: File deleted!")
    }
}

extension FileStorage {
    enum StorageError: Error {
        case cantCreateFile
        case fileExists
        case fileChanged
    }
}
