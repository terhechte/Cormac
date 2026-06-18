@testable import CormacACP
import Foundation
import XCTest

final class ACPWorkspacePathGuardTests: XCTestCase {
    private var workspace: URL!

    override func setUpWithError() throws {
        workspace = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("path-guard-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent("sub"),
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: workspace)
    }

    private func makeGuard() -> ACPWorkspacePathGuard {
        ACPWorkspacePathGuard(rootPath: workspace.path)
    }

    func testAllowsRootItself() throws {
        XCTAssertNoThrow(try makeGuard().validated(workspace.path))
    }

    func testAllowsNestedExistingFile() throws {
        let file = workspace.appendingPathComponent("sub/file.txt")
        try "hello".write(to: file, atomically: true, encoding: .utf8)
        let validated = try makeGuard().validated(file.path)
        XCTAssertEqual("hello", try String(contentsOfFile: validated, encoding: .utf8))
    }

    func testAllowsNewFilePathThatDoesNotExistYet() throws {
        let file = workspace.appendingPathComponent("sub/not-created-yet.txt")
        XCTAssertNoThrow(try makeGuard().validated(file.path))
    }

    func testAllowsWorkspaceUnderPrivateTmpAlias() throws {
        // NSTemporaryDirectory lives under /var or /tmp, both symlinks into
        // /private on macOS. Referencing the workspace through the /private
        // spelling must still validate.
        let aliased = "/private" + workspace.path
        guard FileManager.default.fileExists(atPath: aliased) else {
            throw XCTSkip("Temporary directory is not aliased under /private on this system")
        }
        XCTAssertNoThrow(try makeGuard().validated(aliased + "/sub"))
    }

    func testRejectsSiblingWithCommonPrefix() throws {
        // "/root-extra" must not pass a naive hasPrefix("/root") check.
        XCTAssertThrowsError(try makeGuard().validated(workspace.path + "-extra/file.txt"))
    }

    func testRejectsDotDotEscape() throws {
        let escape = workspace.appendingPathComponent("sub/../../../../etc/hosts").path
        XCTAssertThrowsError(try makeGuard().validated(escape))
    }

    func testRejectsAbsolutePathOutsideRoot() throws {
        XCTAssertThrowsError(try makeGuard().validated("/etc/hosts"))
    }

    func testRejectsSymlinkPointingOutsideWorkspace() throws {
        let link = workspace.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(
            atPath: link.path,
            withDestinationPath: "/etc"
        )
        XCTAssertThrowsError(try makeGuard().validated(link.path))
        XCTAssertThrowsError(try makeGuard().validated(link.appendingPathComponent("hosts").path))
    }

    func testRejectsDanglingSymlinkPointingOutsideWorkspace() throws {
        // Writing through a dangling symlink creates the target file, so a
        // link to a non-existent outside path is still an escape.
        let link = workspace.appendingPathComponent("dangling")
        try FileManager.default.createSymbolicLink(
            atPath: link.path,
            withDestinationPath: "/tmp/path-guard-tests-does-not-exist/\(UUID().uuidString)"
        )
        XCTAssertThrowsError(try makeGuard().validated(link.path))
    }

    func testRejectsRelativeDanglingSymlinkEscape() throws {
        let link = workspace.appendingPathComponent("relative-dangling")
        try FileManager.default.createSymbolicLink(
            atPath: link.path,
            withDestinationPath: "../outside-\(UUID().uuidString).txt"
        )
        XCTAssertThrowsError(try makeGuard().validated(link.path))
    }

    func testAllowsSymlinkPointingInsideWorkspace() throws {
        let target = workspace.appendingPathComponent("sub/target.txt")
        try "inside".write(to: target, atomically: true, encoding: .utf8)
        let link = workspace.appendingPathComponent("inside-link")
        try FileManager.default.createSymbolicLink(
            atPath: link.path,
            withDestinationPath: target.path
        )
        let validated = try makeGuard().validated(link.path)
        XCTAssertEqual("inside", try String(contentsOfFile: validated, encoding: .utf8))
    }

    func testRootSymlinkedWorkspaceStillAllowsMembers() throws {
        // A workspace opened through a symlinked root (common with /tmp)
        // must accept its own members referenced through the same alias.
        let alias = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("path-guard-alias-\(UUID().uuidString)")
        try FileManager.default.createSymbolicLink(
            atPath: alias.path,
            withDestinationPath: workspace.path
        )
        defer { try? FileManager.default.removeItem(at: alias) }
        let aliasGuard = ACPWorkspacePathGuard(rootPath: alias.path)
        XCTAssertNoThrow(try aliasGuard.validated(alias.appendingPathComponent("sub").path))
        XCTAssertNoThrow(try aliasGuard.validated(workspace.appendingPathComponent("sub").path))
        XCTAssertThrowsError(try aliasGuard.validated("/etc/hosts"))
    }
}
