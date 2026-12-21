import Foundation
import GRDB
@testable import WalletCore

/// Runs `body` with a hash storage in a new temporary directory, removed afterwards, and the path of its database file.
func withMerkleHashStorage(_ body: (MerkleTransactionHashStorage, String) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let storage = try MerkleTransactionHashStorage(databaseDirectoryUrl: directory, databaseFileName: "hash")
    try body(storage, directory.appendingPathComponent("hash.sqlite").path)
}

/// Changes the database through a second connection, closed before the caller checks anything.
func executeOnMerkleHashDatabase(sql: String, databasePath: String) throws {
    let queue = try DatabaseQueue(path: databasePath)
    try queue.write { try $0.execute(sql: sql) }
    try queue.close()
}
