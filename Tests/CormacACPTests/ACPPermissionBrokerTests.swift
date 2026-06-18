import ACPModel
@testable import CormacACP
import Foundation
import XCTest

final class ACPPermissionBrokerTests: XCTestCase {
    private func makeRequest(id: String) -> RequestPermissionRequest {
        RequestPermissionRequest(
            options: [PermissionOption(kind: "allow_once", name: "Allow", optionId: "allow")],
            sessionId: SessionId("test-session"),
            toolCall: ToolCallUpdate(toolCallId: id, title: "Run command")
        )
    }

    func testResolvePermissionCompletesPendingRequest() async {
        let broker = ACPPermissionBroker(eventSink: { _ in })
        let request = makeRequest(id: "perm-1")
        async let response = broker.requestPermission(request)
        // Give the request a moment to park its continuation.
        try? await Task.sleep(nanoseconds: 50_000_000)
        await broker.resolvePermission(id: "perm-1", optionID: "allow")
        let outcome = await response.outcome
        XCTAssertEqual(outcome.outcome, "selected")
        XCTAssertEqual(outcome.optionId, "allow")
    }

    func testCancelAllResolvesPendingRequestAsCancelled() async {
        let broker = ACPPermissionBroker(eventSink: { _ in })
        let request = makeRequest(id: "perm-2")
        async let response = broker.requestPermission(request)
        try? await Task.sleep(nanoseconds: 50_000_000)
        await broker.cancelAll()
        let outcome = await response.outcome
        XCTAssertEqual(outcome.outcome, "cancelled")
    }

    func testRequestAfterCancelAllResolvesImmediatelyInsteadOfHanging() async {
        let broker = ACPPermissionBroker(eventSink: { _ in })
        await broker.cancelAll()
        // Must not park a continuation nobody will ever resolve.
        let request = makeRequest(id: "perm-3")
        let response = await withTimeout(seconds: 2) {
            await broker.requestPermission(request)
        }
        XCTAssertEqual(response?.outcome.outcome, "cancelled")
    }

    private func withTimeout<T: Sendable>(
        seconds: UInt64,
        _ operation: @escaping @Sendable () async -> T
    ) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await operation() }
            group.addTask {
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
