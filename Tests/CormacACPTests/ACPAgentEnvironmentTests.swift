@testable import CormacACP
import Foundation
import XCTest

final class ACPAgentEnvironmentTests: XCTestCase {
    func testResolvesBareExecutableAgainstPath() throws {
        let directory = try makeTemporaryDirectory()
        let executable = directory.appendingPathComponent("npx")
        XCTAssertTrue(FileManager.default.createFile(atPath: executable.path, contents: Data()))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let resolved = ACPAgentEnvironment.resolvedExecutablePath(
            "npx",
            environment: ["PATH": directory.path]
        )

        XCTAssertEqual(resolved, executable.path)
    }

    func testLeavesMissingBareExecutableUnchanged() {
        let resolved = ACPAgentEnvironment.resolvedExecutablePath(
            "missing-acp-client",
            environment: ["PATH": FileManager.default.temporaryDirectory.path]
        )

        XCTAssertEqual(resolved, "missing-acp-client")
    }

    func testExpandsTildeExecutablePath() {
        let resolved = ACPAgentEnvironment.resolvedExecutablePath(
            "~/bin/acp-client",
            environment: [:]
        )

        XCTAssertEqual(resolved, ("~/bin/acp-client" as NSString).expandingTildeInPath)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cormac-acp-env-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }
}
