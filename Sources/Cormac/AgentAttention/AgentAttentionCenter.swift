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
    var actions: [AgentAttentionAction]?
    var allowsTextResponse: Bool?
    var textResponsePlaceholder: String?
    var responseFilePath: String?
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
        actions: [AgentAttentionAction]? = nil,
        allowsTextResponse: Bool? = nil,
        textResponsePlaceholder: String? = nil,
        responseFilePath: String? = nil,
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
        self.actions = actions
        self.allowsTextResponse = allowsTextResponse
        self.textResponsePlaceholder = textResponsePlaceholder
        self.responseFilePath = responseFilePath
        self.createdAt = createdAt
    }
}

enum AgentAttentionActionStyle: String, Codable, Sendable {
    case primary
    case secondary
    case destructive
}

struct AgentAttentionAction: Codable, Identifiable, Sendable {
    var id: String
    var label: String
    var style: AgentAttentionActionStyle

    init(id: String, label: String, style: AgentAttentionActionStyle = .secondary) {
        self.id = id
        self.label = label
        self.style = style
    }
}

struct AgentAttentionResponse: Sendable {
    var actionID: String
    var text: String?
}

struct CormacControlRequest: Codable, Sendable {
    var id: String
    var kind: String
    var command: String
    var arguments: [String: String]
    var workspaceID: String?
    var entryID: String?
    var paneID: String?
    var cwd: String?
    var responseFilePath: String?
    var createdAt: Date
}

struct CormacControlResponse: Codable, Sendable {
    var ok: Bool
    var error: String?
    var result: CormacBrowserToolResult?

    static func success(_ result: CormacBrowserToolResult) -> CormacControlResponse {
        CormacControlResponse(ok: true, error: nil, result: result)
    }

    static func failure(_ message: String) -> CormacControlResponse {
        CormacControlResponse(ok: false, error: message, result: nil)
    }
}

struct CormacBrowserToolResult: Codable, Sendable {
    var message: String?
    var workspaceID: String?
    var entryID: String?
    var paneID: String?
    var url: String?
    var title: String?
    var text: String?
    var html: String?
    var value: String?
    var screenshotPath: String?
    var elements: [CormacBrowserElement]?
    var options: [CormacBrowserDropdownOption]?
    var browsers: [CormacBrowserCardSummary]?

    init(
        message: String? = nil,
        workspaceID: String? = nil,
        entryID: String? = nil,
        paneID: String? = nil,
        url: String? = nil,
        title: String? = nil,
        text: String? = nil,
        html: String? = nil,
        value: String? = nil,
        screenshotPath: String? = nil,
        elements: [CormacBrowserElement]? = nil,
        options: [CormacBrowserDropdownOption]? = nil,
        browsers: [CormacBrowserCardSummary]? = nil
    ) {
        self.message = message
        self.workspaceID = workspaceID
        self.entryID = entryID
        self.paneID = paneID
        self.url = url
        self.title = title
        self.text = text
        self.html = html
        self.value = value
        self.screenshotPath = screenshotPath
        self.elements = elements
        self.options = options
        self.browsers = browsers
    }
}

struct CormacBrowserElement: Codable, Sendable {
    var index: Int
    var tag: String
    var type: String?
    var role: String?
    var text: String
    var placeholder: String?
    var value: String?
    var href: String?
    var isEnabled: Bool
}

struct CormacBrowserDropdownOption: Codable, Sendable {
    var index: Int
    var value: String
    var label: String
    var isSelected: Bool
}

struct CormacBrowserCardSummary: Codable, Sendable {
    var index: Int
    var workspaceID: String
    var entryID: String
    var paneID: String?
    var title: String
    var url: String?
    var isActive: Bool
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
    var onControlRequest: ((CormacControlRequest) async -> CormacControlResponse)?

    private var eventsByID: [String: AgentAttentionEvent] = [:]
    private var activeEventsByID: [String: AgentAttentionEvent] = [:]
    private var responseHandlers: [String: (AgentAttentionResponse) -> Void] = [:]
    private var recentFingerprints: [String: Date] = [:]
    private var inboxSource: DispatchSourceFileSystemObject?
    private var inboxFileDescriptor: CInt = -1
    private var controlInboxSource: DispatchSourceFileSystemObject?
    private var controlInboxFileDescriptor: CInt = -1
    private var registeredSystemNotificationCategories: [String: UNNotificationCategory] = [:]
    private let decoder = JSONDecoder()

    private override init() {
        decoder.dateDecodingStrategy = .iso8601
        super.init()
    }

    func start() {
        AgentHookBridge.shared.synchronizeEnabledState()
        AgentHookBridge.shared.installEnabledHooks()
        CormacControlBridge.shared.prepareIfNeeded()
        if Self.canUseUserNotifications {
            UNUserNotificationCenter.current().delegate = self
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
        }
        startWatchingHookInbox()
        startWatchingControlInbox()
        installBecomeActiveDrain()
    }

    /// Surface authorization status for system banners — used by the
    /// settings panel so the user knows whether banners will actually
    /// show.
    enum NotificationAuthorizationState: Sendable {
        case unsupported
        case notDetermined
        case denied
        case authorized
        case provisional

        var displaySummary: String {
            switch self {
            case .unsupported:
                return "System banners are unavailable when Cormac runs outside a signed .app bundle."
            case .notDetermined:
                return "Banner permission has not been requested yet — open Cormac once with hooks enabled."
            case .denied:
                return "System banners are blocked. Enable them in System Settings → Notifications → Cormac."
            case .authorized:
                return "System banners are enabled."
            case .provisional:
                return "System banners are running in provisional mode."
            }
        }
    }

    func notificationAuthorizationState() async -> NotificationAuthorizationState {
        guard Self.canUseUserNotifications else { return .unsupported }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized:
            return .authorized
        case .provisional:
            return .provisional
        case .ephemeral:
            return .authorized
        @unknown default:
            return .notDetermined
        }
    }

    func submit(
        _ event: AgentAttentionEvent,
        responseHandler: ((AgentAttentionResponse) -> Void)? = nil,
        forceFloatingWindow: Bool = false
    ) {
        if event.source == .hook,
           !AppPreferences.shared.cliAgentNotificationHooksEnabled {
            respondToHook(event: event, response: AgentAttentionResponse(actionID: "fallback", text: nil))
            return
        }
        pruneFingerprints()
        let fingerprint = Self.fingerprint(for: event)
        // Dedup window: drop a duplicate fingerprint we've seen recently.
        // Skip dedup when the caller passes a `responseHandler` — those
        // are blocking continuations (ACP permission requests, hook
        // decisions) and silently dropping them strands the caller.
        if responseHandler == nil,
           let lastSeen = recentFingerprints[fingerprint],
           Date().timeIntervalSince(lastSeen) < 20 {
            if event.source == .hook {
                respondToHook(event: event, response: AgentAttentionResponse(actionID: "fallback", text: nil))
            }
            return
        }
        recentFingerprints[fingerprint] = Date()
        eventsByID[event.id] = event
        activeEventsByID[event.id] = event
        if let responseHandler {
            responseHandlers[event.id] = responseHandler
        }
        postAttentionChange()

        switch AppPreferences.shared.agentNotificationDeliveryMode {
        case .cormacFloatingWindows:
            AgentAttentionFloatingWindowManager.shared.present(event)
        case .macOSBanners:
            if forceFloatingWindow {
                AgentAttentionFloatingWindowManager.shared.present(event)
            } else {
                deliverSystemNotificationOrFallback(event)
            }
        }
    }

    func openNotification(eventID: String) {
        guard let event = eventsByID[eventID] ?? activeEventsByID[eventID] else { return }
        activeEventsByID.removeValue(forKey: eventID)
        AgentAttentionFloatingWindowManager.shared.dismiss(eventID: eventID)
        postAttentionChange()
        onActivate?(event)
    }

    func resolve(eventID: String, actionID: String, text: String?) {
        guard let event = eventsByID[eventID] ?? activeEventsByID[eventID] else { return }
        let response = AgentAttentionResponse(actionID: actionID, text: text)
        if let handler = responseHandlers.removeValue(forKey: eventID) {
            handler(response)
        } else {
            respondToHook(event: event, response: response)
        }
        activeEventsByID.removeValue(forKey: eventID)
        AgentAttentionFloatingWindowManager.shared.dismiss(eventID: eventID)
        postAttentionChange()
    }

    func clearEvent(eventID: String) {
        let removedEvent = eventsByID.removeValue(forKey: eventID) != nil
        let removedActiveEvent = activeEventsByID.removeValue(forKey: eventID) != nil
        responseHandlers.removeValue(forKey: eventID)
        AgentAttentionFloatingWindowManager.shared.dismiss(eventID: eventID)
        if Self.canUseUserNotifications {
            let notificationID = "agent-attention-\(eventID)"
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [notificationID])
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [notificationID])
        }
        if removedEvent || removedActiveEvent {
            postAttentionChange()
        }
    }

    func dismissFloatingWindow(eventID: String) {
        guard let event = eventsByID[eventID] ?? activeEventsByID[eventID] else { return }
        if !event.isActionable {
            activeEventsByID.removeValue(forKey: eventID)
            AgentAttentionFloatingWindowManager.shared.dismiss(eventID: eventID)
            postAttentionChange()
        } else if event.source == .hook {
            resolve(eventID: eventID, actionID: "fallback", text: nil)
        } else {
            AgentAttentionFloatingWindowManager.shared.dismiss(eventID: eventID)
        }
    }

    func hasAttention(workspaceID: Workspace.ID) -> Bool {
        activeEventsByID.values.contains { event in
            event.matches(workspaceID: workspaceID)
        }
    }

    /// Currently-pending events, oldest first. Used by the agent control
    /// center modal to render the "needs attention" list.
    func pendingEvents() -> [AgentAttentionEvent] {
        activeEventsByID.values.sorted { $0.createdAt < $1.createdAt }
    }

    /// Look up a pending event by id. Used when the modal needs to act on
    /// an event but state may have shifted since the snapshot was taken.
    func pendingEvent(id: String) -> AgentAttentionEvent? {
        activeEventsByID[id] ?? eventsByID[id]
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
        let actionID = response.actionIdentifier
        let responseText = (response as? UNTextInputNotificationResponse)?.userText
        Task { @MainActor in
            guard let eventID else { return }
            switch actionID {
            case UNNotificationDefaultActionIdentifier:
                self.openNotification(eventID: eventID)
            case UNNotificationDismissActionIdentifier:
                self.dismissFloatingWindow(eventID: eventID)
            default:
                self.resolve(eventID: eventID, actionID: actionID, text: responseText)
            }
        }
        completionHandler()
    }

    private func deliverSystemNotificationOrFallback(_ event: AgentAttentionEvent) {
        guard Self.canUseUserNotifications else {
            if event.isActionable {
                AgentAttentionFloatingWindowManager.shared.present(event)
            }
            return
        }

        Task { @MainActor in
            guard self.eventsByID[event.id] != nil || self.activeEventsByID[event.id] != nil else { return }
            let state = await self.notificationAuthorizationState()
            switch state {
            case .authorized, .provisional:
                self.postSystemNotification(event)
            case .notDetermined:
                let granted = await Self.requestUserNotificationAuthorization()
                if granted {
                    self.postSystemNotification(event)
                } else if event.isActionable {
                    AgentAttentionFloatingWindowManager.shared.present(event)
                }
            case .denied, .unsupported:
                if event.isActionable {
                    AgentAttentionFloatingWindowManager.shared.present(event)
                }
            }
        }
    }

    private func postSystemNotification(_ event: AgentAttentionEvent) {
        let content = UNMutableNotificationContent()
        content.title = event.title
        content.body = event.message
        content.sound = .default
        content.userInfo = ["agentAttentionID": event.id]
        if let categoryIdentifier = registerSystemNotificationCategory(for: event) {
            content.categoryIdentifier = categoryIdentifier
        }

        let request = UNNotificationRequest(
            identifier: "agent-attention-\(event.id)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    private func registerSystemNotificationCategory(for event: AgentAttentionEvent) -> String? {
        let actions = Self.systemNotificationActions(for: event)
        guard !actions.isEmpty else { return nil }

        let identifier = "agent-attention-actions-\(event.id)"
        let category = UNNotificationCategory(
            identifier: identifier,
            actions: actions,
            intentIdentifiers: [],
            options: []
        )
        registeredSystemNotificationCategories[identifier] = category
        UNUserNotificationCenter.current().setNotificationCategories(Set(registeredSystemNotificationCategories.values))
        return identifier
    }

    private static func systemNotificationActions(for event: AgentAttentionEvent) -> [UNNotificationAction] {
        var actions = event.actions ?? []
        if actions.isEmpty, event.allowsTextResponse == true {
            actions = [AgentAttentionAction(id: "submit", label: "Submit", style: .primary)]
        }

        return actions.prefix(4).map { action in
            var options: UNNotificationActionOptions = []
            if action.style == .destructive {
                options.insert(.destructive)
            }
            if action.style == .primary {
                options.insert(.foreground)
            }

            if event.allowsTextResponse == true,
               action.style != .destructive {
                return UNTextInputNotificationAction(
                    identifier: action.id,
                    title: action.label,
                    options: options,
                    textInputButtonTitle: "Send",
                    textInputPlaceholder: event.textResponsePlaceholder ?? "Reply"
                )
            }

            return UNNotificationAction(
                identifier: action.id,
                title: action.label,
                options: options
            )
        }
    }

    nonisolated private static func requestUserNotificationAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    private func installBecomeActiveDrain() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.drainHookInbox()
                self?.drainControlInbox()
            }
        }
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

    private func startWatchingControlInbox() {
        let inboxURL = CormacControlBridge.shared.inboxURL
        try? FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
        drainControlInbox()

        if controlInboxFileDescriptor >= 0 {
            close(controlInboxFileDescriptor)
            controlInboxFileDescriptor = -1
        }

        controlInboxFileDescriptor = open(inboxURL.path, O_EVTONLY)
        guard controlInboxFileDescriptor >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: controlInboxFileDescriptor,
            eventMask: [.write, .extend, .attrib, .rename],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.drainControlInbox()
        }
        source.setCancelHandler { [fd = controlInboxFileDescriptor] in
            if fd >= 0 { close(fd) }
        }
        source.resume()
        controlInboxSource = source
    }

    private func drainControlInbox() {
        let inboxURL = CormacControlBridge.shared.inboxURL
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: inboxURL,
            includingPropertiesForKeys: nil
        )) ?? []

        for url in urls where url.pathExtension == "json" {
            guard let data = try? Data(contentsOf: url),
                  let request = try? decoder.decode(CormacControlRequest.self, from: data) else {
                try? FileManager.default.removeItem(at: url)
                continue
            }
            try? FileManager.default.removeItem(at: url)

            Task { @MainActor in
                let response = await self.handleControlRequest(request)
                self.writeControlResponse(response, for: request)
            }
        }
    }

    private func handleControlRequest(_ request: CormacControlRequest) async -> CormacControlResponse {
        guard let onControlRequest else {
            return .failure("Cormac control tools are not ready.")
        }
        return await onControlRequest(request)
    }

    private func writeControlResponse(_ response: CormacControlResponse, for request: CormacControlRequest) {
        guard let responseFilePath = request.responseFilePath else { return }
        do {
            let url = URL(fileURLWithPath: responseFilePath)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(response)
            try data.write(to: url, options: .atomic)
        } catch {}
    }

    private func pruneFingerprints() {
        let cutoff = Date().addingTimeInterval(-120)
        recentFingerprints = recentFingerprints.filter { $0.value > cutoff }
    }

    private func postAttentionChange() {
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private func respondToHook(event: AgentAttentionEvent, response: AgentAttentionResponse) {
        guard let responseFilePath = event.responseFilePath else { return }
        let payload: [String: Any] = [
            "actionID": response.actionID,
            "text": response.text ?? "",
        ]
        do {
            let url = URL(fileURLWithPath: responseFilePath)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: url, options: .atomic)
        } catch {}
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

    private static var canUseUserNotifications: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }
}

extension AgentAttentionEvent {
    var isActionable: Bool {
        !(actions ?? []).isEmpty || allowsTextResponse == true || responseFilePath != nil
    }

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
