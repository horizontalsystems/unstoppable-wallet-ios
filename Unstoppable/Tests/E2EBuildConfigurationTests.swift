import Foundation
import Testing

/// Reads the project file, so that no Debug-E2E build configuration can lose its E2E compilation condition.
/// The condition is the only thing that makes the app enable the E2E run-time flag; without it the E2E build
/// compiles that call out and behaves like a plain debug build, with nothing failing.
struct E2EBuildConfigurationTests {
    private static let testsDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()

    private static let projectFile = testsDirectory
        .appendingPathComponent("../Unstoppable.xcodeproj/project.pbxproj")
        .standardizedFileURL

    private static func read(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    /// Both forms Xcode writes for a list setting are accepted: a string of space-separated values and an array.
    private static func conditionValues(in lines: ArraySlice<Substring>) -> Set<String>? {
        let key = "SWIFT_ACTIVE_COMPILATION_CONDITIONS = "
        let quotes = CharacterSet(charactersIn: "\"")

        guard let index = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix(key) }) else {
            return nil
        }

        var value = lines[index].trimmingCharacters(in: .whitespaces).dropFirst(key.count)
            .trimmingCharacters(in: .whitespaces)

        if value == "(" {
            var values = Set<String>()
            for line in lines[lines.index(after: index)...] {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed == ");" {
                    break
                }
                var item = trimmed
                if item.hasSuffix(",") {
                    item.removeLast()
                }
                item = item.trimmingCharacters(in: quotes)
                if !item.isEmpty, item != "$(inherited)" {
                    values.insert(item)
                }
            }
            return values
        }

        if value.hasSuffix(";") {
            value.removeLast()
        }
        value = value.trimmingCharacters(in: quotes)
        return Set(value.split(whereSeparator: { $0.isWhitespace }).map(String.init)).subtracting(["$(inherited)"])
    }

    @Test func debugE2EKeepsTheE2ECondition() throws {
        try #require(FileManager.default.fileExists(atPath: Self.projectFile.path))

        let text = try Self.read(Self.projectFile)
        let chunks = text.components(separatedBy: "isa = XCBuildConfiguration;").dropFirst()

        var count = 0
        for chunk in chunks {
            let lines = chunk.split(separator: "\n", omittingEmptySubsequences: false)
            guard let nameIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("name = ") }) else {
                continue
            }

            let name = lines[nameIndex].trimmingCharacters(in: .whitespaces)
                .dropFirst("name = ".count)
                .trimmingCharacters(in: CharacterSet(charactersIn: ";\""))
            guard name == "Debug-E2E", let values = Self.conditionValues(in: lines[...nameIndex]) else { continue }

            count += 1
            #expect(values.contains("E2E"), "Debug-E2E lost the E2E condition: \(values.sorted())")
        }

        #expect(count >= 1)
    }
}
