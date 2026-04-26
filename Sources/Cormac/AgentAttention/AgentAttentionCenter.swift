import AppKit
import Darwin
import Foundation
import UserNotifications

enum AgentAttentionKind: String, Codable, Sendable {
    case permission
    case question
    case idle
    case denied
    case stopped
    case unknown
}

enum AgentAttentionSource: String, Codable, Sendable {
    case acp
    case hook
    case terminal
}

struct AgentAttentionEvent: Codable, Identifiable, Sendable {
    var id: String
    var source: AgentAttentionSource
    var agent: String
    var eventName: String?
    var kind: AgentAttentionKind
    var title: String
    var message: String
    var detail: String?
    var workspaceID: String?
    var entryID: String?
    var paneID: String?
    var cwd: String?
    var sessionID: String?
    var toolName: String?
    var command: String?
    var createdAt: Date

    init(
        id: String = UUID().uuidString,
        source: AgentAttentionSource,
        agent: String,
        eventName: String? = nil,
        kind: AgentAttentionKind,
        title: String,
        message: String,
        detail: String? = nil,
        workspaceID: String? = nil,
        entryID: String? = nil,
        paneID: String? = nil,
        cwd: String? = nil,
        sessionID: String? = nil,
        toolName: String? = nil,
        command: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.source = source
        self.agent = agent
        self.eventName = eventName
        self.kind = kind
        self.title = title
        self.message = message
        self.detail = detail
        self.workspaceID = workspaceID
        self.entryID = entryID
        self.paneID = paneID
        self.cwd = cwd
        self.sessionID = sessionID
        self.toolName = toolName
        self.command = command
        self.createdAt = createdAt
    }
}

struct AgentEntryAttentionState: Sendable {
    var hasEntryAttention = false
    var paneIDs: Set<PaneID> = []

    var hasAnyAttention: Bool {
        hasEntryAttention || !paneIDs.isEmpty
    }
}

@MainActor
final class AgentAttentionCenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AgentAttentionCenter()

    nonisolated static let didChange = Notification.Name("Cormac.AgentAttentionCenter.didChange")

    var onActivate: ((AgentAttentionEvent) -> Void)?

    private var eventsByID: [String: AgentAttentionEvent] = [:]
    private var activeEventsByID: [String: AgentAttentionEvent] = [:]
    private var recentFingerprints: [String: Date] = [:]
    private var inboxSource: DispatchSourceFileSystemObject?
    private var inboxFileDescriptor: CInt = -1
    private let decoder = JSONDecoder()

    private override init() {
        decoder.dateDecodingStrategy = .iso8601
        super.init()
    }

    func start() {
        AgentHookBridge.shared.synchronizeEnabledState()
        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        startWatchingHookInbox()
    }

    func submit(_ event: AgentAttentionEvent) {
        if event.source == .hook,
           !AppPreferences.shared.cliAgentNotificationHooksEnabled {
            return
        }
        pruneFingerprints()
        let fingerprint = Self.fingerprint(for: event)
        if let lastSeen = recentFingerprints[fingerprint],
           Date().timeIntervalSince(lastSeen) < 20 {
            return
        }
        recentFingerprints[fingerprint] = Date()
        eventsByID[event.id] = event
        activeEventsByID[event.id] = event
        postAttentionChange()

        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = event.message
        content.sound = .default
        content.userInfo = ["agentAttentionID": event.id]

        let request = UNNotificationRequest(
            identifier: "agent-attention-\(event.id)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    func hasAttention(workspaceID: Workspace.ID) -> Bool {
        activeEventsByID.values.contains { event in
            event.matches(workspaceID: workspaceID)
        }
    }

    func entryState(workspaceID: Workspace.ID, entryID: WorkspaceEntry.ID) -> AgentEntryAttentionState {
        var state = AgentEntryAttentionState()
        for event in activeEventsByID.values {
            guard event.matches(workspaceID: workspaceID),
                  event.matches(entryID: entryID) else {
                continue
            }
            if let paneID = event.resolvedPaneID {
                state.paneIDs.insert(paneID)
            } else {
                state.hasEntryAttention = true
            }
        }
        return state
    }

    func clearAttention(
        workspaceID: Workspace.ID,
        entryID: WorkspaceEntry.ID? = nil,
        paneID: PaneID? = nil
    ) {
        let before = activeEventsByID.count
        activeEventsByID = activeEventsByID.filter { _, event in
            guard event.matches(workspaceID: workspaceID) else { return true }
            guard let entryID else { return false }
            guard event.matches(entryID: entryID) else { return true }
            guard let paneID else { return false }
            guard let eventPaneID = event.resolvedPaneID else { return false }
            return eventPaneID != paneID
        }
        if activeEventsByID.count != before {
            postAttentionChange()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if #available(macOS 11.0, *) {
            completionHandler([.banner, .sound])
        } else {
            completionHandler([.alert, .sound])
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let eventID = response.notification.request.content.userInfo["agentAttentionID"] as? String
        Task { @MainActor in
            if let eventID,
               let event = self.eventsByID[eventID] {
                self.onActivate?(event)
            }
        }
        completionHandler()
    }

    private func startWatchingHookInbox() {
        let inboxURL = AgentHookBridge.shared.inboxURL
        try? FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
        drainHookInbox()

        if inboxFileDescriptor >= 0 {
            close(inboxFileDescriptor)
            inboxFileDescriptor = -1
        }

        inboxFileDescriptor = open(inboxURL.path, O_EVTONLY)
        guard inboxFileDescriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: inboxFileDescriptor,
            eventMask: [.write, .extend, .attrib, .rename],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.drainHookInbox()
        }
        source.setCancelHandler { [fd = inboxFileDescriptor] in
            if fd >= 0 { close(fd) }
        }
        source.resume()
        inboxSource = source
    }

    private func drainHookInbox() {
        let inboxURL = AgentHookBridge.shared.inboxURL
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: inboxURL,
            includingPropertiesForKeys: nil
        )) ?? []

        for url in urls where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let event = try? decoder.decode(AgentAttentionEvent.self, from: data) else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            try? FileManager.default.removeItem(at: url)
            submit(event)
        }
    }

    private func pruneFingerprints() {
        let cutoff = Date().addingTimeInterval(-120)
        recentFingerprints = recentFingerprints.filter { $0.value > cutoff }
    }

    private func postAttentionChange() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private static func fingerprint(for event: AgentAttentionEvent) -> String {
        [
            event.agent,
            event.kind.rawValue,
            event.workspaceID ?? "",
            event.entryID ?? "",
            event.paneID ?? "",
            event.toolName ?? "",
            event.command ?? "",
            event.message,
        ].joined(separator: "\u{1f}")
    }
}

private extension AgentAttentionEvent {
    var resolvedWorkspaceID: Workspace.ID? {
        workspaceID.flatMap(UUID.init(uuidString:))
    }

    var resolvedEntryID: WorkspaceEntry.ID? {
        entryID.flatMap(UUID.init(uuidString:))
    }

    var resolvedPaneID: PaneID? {
        paneID.flatMap(UUID.init(uuidString:))
    }

    func matches(workspaceID: Workspace.ID) -> Bool {
        resolvedWorkspaceID == workspaceID
    }

    func matches(entryID: WorkspaceEntry.ID) -> Bool {
        resolvedEntryID == entryID
    }
}
