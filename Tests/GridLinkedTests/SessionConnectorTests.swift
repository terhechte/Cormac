import Foundation
import GridLinked
import XCTest

final class SessionConnectorTests: XCTestCase {
    func testSyncCacheHandleMergesStoredEntriesBackIntoDiskCache() async throws {
        let temp = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: temp) }

        let cache = SessionDiskCache(fileURL: temp.appendingPathComponent("sessions-cache.json"))
        await cache.load()

        let source = temp.appendingPathComponent("session.jsonl")
        let mtime = Date()
        let conversation = Conversation(
            provider: .claudeCode,
            externalID: "cache-session",
            sourcePath: source
        )

        let handle = await cache.makeSyncHandle()
        handle.store(conversation, path: source.path, mtime: mtime)
        await cache.merge(handle)

        let cached = await cache.entry(for: source.path, mtime: mtime)
        XCTAssertEqual(cached?.externalID, "cache-session")
    }

    func testClaudeExternalIDUsesSessionIDInsteadOfProjectRelativePath() throws {
        let temp = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: temp) }

        let sessionID = "a2138d33-c180-4f67-848f-68611d5eabd1"
        let project = temp
            .appendingPathComponent("projects", isDirectory: true)
            .appendingPathComponent("-Users-terhechte-Developer-Swift-Pinkish", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)

        let file = project.appendingPathComponent("\(sessionID).jsonl")
        try write(
            """
            {"type":"user","sessionId":"\(sessionID)","cwd":"/Users/terhechte/Developer/Swift/Pinkish","timestamp":"2026-05-24T10:00:00Z","message":{"role":"user","content":"Fix session resume"}}
            """,
            to: file
        )

        let conversations = try ClaudeCodeConnector().scan(ScanContext(dataDir: temp))

        XCTAssertEqual(conversations.count, 1)
        XCTAssertEqual(conversations[0].externalID, sessionID)
    }

    func testCodexExternalIDUsesSessionMetaIDInsteadOfRolloutRelativePath() throws {
        let temp = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: temp) }

        let sessionID = "019a48f1-1a92-7461-ad59-20d131625798"
        let day = temp
            .appendingPathComponent("sessions", isDirectory: true)
            .appendingPathComponent("2026", isDirectory: true)
            .appendingPathComponent("05", isDirectory: true)
            .appendingPathComponent("24", isDirectory: true)
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)

        let file = day.appendingPathComponent("rollout-2026-05-24T10-00-00-\(sessionID).jsonl")
        try write(
            """
            {"timestamp":"2026-05-24T10:00:00Z","type":"session_meta","payload":{"id":"\(sessionID)","cwd":"/Users/terhechte/Developer/Swift/Cormac"}}
            {"timestamp":"2026-05-24T10:00:01Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Fix session resume"}]}}
            """,
            to: file
        )

        let context = ScanContext(scanRoots: [ScanRoot(path: temp)])
        let conversations = try CodexConnector().scan(context)

        XCTAssertEqual(conversations.count, 1)
        XCTAssertEqual(conversations[0].externalID, sessionID)
    }

    func testCodexTitleSkipsSyntheticEnvironmentContext() throws {
        let temp = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: temp) }

        let sessionID = "019a48f1-1a92-7461-ad59-20d131625798"
        let sessions = temp.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)

        let file = sessions.appendingPathComponent("rollout-2026-05-24T10-00-00-\(sessionID).jsonl")
        try write(
            """
            {"timestamp":"2026-05-24T10:00:00Z","type":"session_meta","payload":{"id":"\(sessionID)","cwd":"/Users/terhechte/Developer/Swift/Cormac"}}
            {"timestamp":"2026-05-24T10:00:01Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"<environment_context>\\n  <cwd>/Users/terhechte/Developer/Swift/Cormac</cwd>\\n</environment_context>"}]}}
            {"timestamp":"2026-05-24T10:00:02Z","type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Fix the sidebar title for Codex history"}]}}
            """,
            to: file
        )

        let conversations = try CodexConnector().scan(ScanContext(scanRoots: [ScanRoot(path: temp)]))

        XCTAssertEqual(conversations.count, 1)
        XCTAssertEqual(conversations[0].title, "Fix the sidebar title for Codex history")
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("GridLinkedTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ contents: String, to url: URL) throws {
        try contents
            .appending("\n")
            .write(to: url, atomically: true, encoding: .utf8)
    }
}
