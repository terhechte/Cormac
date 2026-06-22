import ACPModel
@testable import CormacACP
import Foundation
import XCTest

final class ACPPermissionBrokerTests: XCTestCase {
    private func makeRequest(
        id: String,
        options: [PermissionOption] = [PermissionOption(kind: "allow_once", name: "Allow", optionId: "allow")]
    ) -> RequestPermissionRequest {
        RequestPermissionRequest(
            options: options,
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

    func testAutoAcceptResolvesImmediatelyWithoutEmittingRequest() async {
        let recorder = ACPEventRecorder()
        let broker = ACPPermissionBroker(eventSink: { event in
            Task { await recorder.append(event) }
        })
        await broker.setAutoAcceptPermissions(true)
        let request = makeRequest(id: "perm-4")

        let response = await withTimeout(seconds: 2) {
            await broker.requestPermission(request)
        }

        XCTAssertEqual(response?.outcome.outcome, "selected")
        XCTAssertEqual(response?.outcome.optionId, "allow")

        try? await Task.sleep(nanoseconds: 50_000_000)
        let events = await recorder.snapshot()
        XCTAssertTrue(events.isEmpty)
    }

    func testAutoAcceptPrefersOneShotAllowOption() async {
        let broker = ACPPermissionBroker(eventSink: { _ in })
        await broker.setAutoAcceptPermissions(true)

        let request = makeRequest(
            id: "perm-5",
            options: [
                PermissionOption(kind: "allow_always", name: "Allow for Session", optionId: "allow-session"),
                PermissionOption(kind: "allow_once", name: "Allow Once", optionId: "allow-once"),
            ]
        )
        let response = await broker.requestPermission(request)

        XCTAssertEqual(response.outcome.outcome, "selected")
        XCTAssertEqual(response.outcome.optionId, "allow-once")
    }

    func testAutoAcceptDoesNotFallbackToRejectOption() async {
        let broker = ACPPermissionBroker(eventSink: { _ in })
        await broker.setAutoAcceptPermissions(true)

        let request = makeRequest(
            id: "perm-6",
            options: [
                PermissionOption(kind: "reject", name: "Deny", optionId: "deny"),
                PermissionOption(kind: "continue", name: "Proceed", optionId: "proceed"),
            ]
        )
        let response = await broker.requestPermission(request)

        XCTAssertEqual(response.outcome.outcome, "selected")
        XCTAssertEqual(response.outcome.optionId, "proceed")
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

private actor ACPEventRecorder {
    private var events: [ACPAgentEvent] = []

    func append(_ event: ACPAgentEvent) {
        events.append(event)
    }

    func snapshot() -> [ACPAgentEvent] {
        events
    }
}
