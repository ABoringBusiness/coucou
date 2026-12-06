import Foundation

@main
enum NvmBinaryLocatorTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("nvm-test-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }

        func makeBin(_ version: String, _ name: String) throws -> String {
            let dir = root.appendingPathComponent("versions/node/\(version)/bin")
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let bin = dir.appendingPathComponent(name)
            try "#!/bin/sh\nexit 0\n".write(to: bin, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
            return bin.path
        }

        func writeAlias(_ name: String, _ value: String) throws {
            let file = root.appendingPathComponent("alias").appendingPathComponent(name)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (value + "\n").write(to: file, atomically: true, encoding: .utf8)
        }

        let v20 = try makeBin("v20.11.0", "codex")
        let v22a = try makeBin("v22.4.1", "codex")
        let v22b = try makeBin("v22.14.0", "codex")
        _ = try makeBin("v23.1.0", "node")

        // Without alias: newest version that actually contains the binary wins (v23 has no codex).
        precondition(NvmBinaryLocator.find("codex", nvmDir: root.path) == v22b)

        // Partial major alias "default -> 20" resolves to v20.11.0 even though v22 is newer.
        try writeAlias("default", "20")
        precondition(NvmBinaryLocator.find("codex", nvmDir: root.path) == v20)

        // Chained alias "default -> lts/jod -> 22.4" resolves to v22.4.1.
        try writeAlias("default", "lts/jod")
        try writeAlias("lts/jod", "22.4")
        precondition(NvmBinaryLocator.find("codex", nvmDir: root.path) == v22a)

        // Alias loop terminates cleanly and falls back to newest installed binary.
        try writeAlias("default", "loop-a")
        try writeAlias("loop-a", "default")
        precondition(NvmBinaryLocator.find("codex", nvmDir: root.path) == v22b)

        print("NvmBinaryLocatorTests: all assertions passed")
    }
}
