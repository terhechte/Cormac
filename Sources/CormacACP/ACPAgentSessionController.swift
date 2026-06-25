import ACP
import ACPModel
import Foundation

public struct ACPAgentPermissionOption: Hashable, Sendable {
    public var kind: String
    public var name: String
    public var optionID: String

    public init(kind: String, name: String, optionID: String) {
        self.kind = kind
        self.name = name
        self.optionID = optionID
    }
}

public struct ACPAgentPermissionRequest: Identifiable, Sendable {
    public var id: String
    public var title: String
    public var detail: String
    public var risk: String?
    public var cwd: String?
    public var command: [String]
    public var options: [ACPAgentPermissionOption]

    public init(
        id: String,
        title: String,
        detail: String,
        risk: String? = nil,
        cwd: String? = nil,
        command: [String] = [],
        options: [ACPAgentPermissionOption]
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.risk = risk
        self.cwd = cwd
        self.command = command
        self.options = options
    }
}

public struct ACPAgentResponseAlert: Sendable {
    public var agentName: String
    public var title: String
    public var message: String
    public var detail: String
    public var workingDirectory: String
    public var sessionID: String?

    public init(
        agentName: String,
        title: String,
        message: String,
        detail: String,
        workingDirectory: String,
        sessionID: String? = nil
    ) {
        self.agentName = agentName
        self.title = title
        self.message = message
        self.detail = detail
        self.workingDirectory = workingDirectory
        self.sessionID = sessionID
    }
}

public struct ACPAgentPromptAttachment: Sendable, Hashable {
    public var name: String
    public var path: String
    public var isImage: Bool

    public init(name: String, path: String, isImage: Bool = false) {
        self.name = name
        self.path = path
        self.isImage = isImage
    }
}

public struct ACPAgentPastConversation: Identifiable, Hashable, Sendable {
    public var id: String { sessionID }
    public var sessionID: String
    public var title: String
    public var cwd: String
    public var updatedAt: String?

    public init(sessionID: String, title: String, cwd: String, updatedAt: String? = nil) {
        self.sessionID = sessionID
        self.title = title
        self.cwd = cwd
        self.updatedAt = updatedAt
    }
}

public enum ACPAgentEvent: Sendable {
    case status(String)
    case userText(String)
    case agentText(String)
    case thoughtText(String)
    case toolCall(ToolCallUpdate)
    case toolUpdate(ToolCallUpdateDetails)
    case plan([String])
    case availableCommands([AvailableCommand])
    case modes(ModesInfo)
    case models(ModelsInfo)
    case configOptions([SessionConfigOption])
    case mode(String)
    case model(String)
    case agentInfo(String)
    case sessionTitle(String)
    case permissionRequest(ACPAgentPermissionRequest)
    case permissionResolved(String)
    case error(String)
    case busy(Bool)
    case sessionID(String)
}

public actor ACPAgentSessionController {
    private let configuration: ACPAgentEntryConfiguration
    private let workingDirectory: String
    private let client = Client()
    private let delegate: ACPHostDelegate
    private let permissionBroker: ACPPermissionBroker
    private let eventSink: @Sendable (ACPAgentEvent) -> Void
    private var sessionId: SessionId?
    private var notificationTask: Task<Void, Never>?
    private var started = false
    private var busy = false

    public init(
        configuration: ACPAgentEntryConfiguration,
        workingDirectory: String,
        eventSink: @escaping @Sendable (ACPAgentEvent) -> Void
    ) {
        self.configuration = configuration
        self.workingDirectory = workingDirectory
        self.eventSink = eventSink
        let permissionBroker = ACPPermissionBroker(eventSink: eventSink)
        self.permissionBroker = permissionBroker
        self.delegate = ACPHostDelegate(
            rootPath: workingDirectory,
            permissionBroker: permissionBroker,
            hostEnvironment: configuration.client.environment
        )
    }

    /// Upper bound on how long the ACP initialize/session handshake may take
    /// before the card gives up and reports a failure.
    private static let handshakeTimeout: TimeInterval = 90

    /// Runs `operation`, throwing `ACPHandshakeTimeoutError` if it doesn't
    /// finish within `seconds`.
    private static func withTimeout<T: Sendable>(
        seconds: TimeInterval,
        _ operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw ACPHandshakeTimeoutError()
            }
            guard let result = try await group.next() else {
                throw ACPHandshakeTimeoutError()
            }
            group.cancelAll()
            return result
        }
    }

    public func start() async {
        guard !started else { return }
        started = true
        eventSink(.status("Starting \(configuration.client.name)…"))
        let launchEnvironment = await ACPAgentEnvironment.mergedEnvironment(
            customEnvironment: configuration.client.environment
        )
        do {
            await client.setDelegate(delegate)
            try await client.launch(
                agentPath: ACPAgentEnvironment.resolvedExecutablePath(
                    configuration.client.executablePath,
                    environment: launchEnvironment
                ),
                arguments: configuration.client.arguments,
                workingDirectory: workingDirectory,
                environment: launchEnvironment
            )
            notificationTask = Task { [client, eventSink] in
                for await notification in await client.notifications {
                    guard notification.method == "session/update",
                          let params = notification.params else { continue }
                    do {
                        let data = try JSONEncoder().encode(params)
                        let decoded = try JSONDecoder().decode(SessionUpdateNotification.self, from: data)
                        eventSink(Self.event(from: decoded.update))
                    } catch {
                        eventSink(.error("Could not decode ACP update: \(error.localizedDescription)"))
                    }
                }
            }

            // Bound the handshake so a wedged agent (e.g. one whose startup is
            // stalled by a misbehaving plugin hook) surfaces a clear failure
            // instead of leaving the card stuck on "Preparing conversation…"
            // forever.
            let capabilities = ClientCapabilities(
                fs: FileSystemCapabilities(readTextFile: true, writeTextFile: true),
                terminal: true
            )
            let initialization = try await client.initialize(
                capabilities: capabilities,
                clientInfo: ClientInfo(name: "cormac", title: "Cormac", version: "1.0"),
                timeout: Self.handshakeTimeout
            )
            if let agentInfo = initialization.agentInfo {
                let title = agentInfo.title ?? agentInfo.name
                eventSink(.agentInfo("\(title) \(agentInfo.version)"))
            }

            var resumed = false
            if let existing = configuration.sessionID, !existing.isEmpty {
                do {
                    let cwd = workingDirectory
                    let loaded = try await Self.withTimeout(seconds: Self.handshakeTimeout) { [client] in
                        try await client.loadSession(sessionId: SessionId(existing), cwd: cwd)
                    }
                    sessionId = loaded.sessionId ?? SessionId(existing)
                    eventSink(.sessionID((loaded.sessionId ?? SessionId(existing)).value))
                    emitSessionOptions(modes: loaded.modes, models: loaded.models, configOptions: loaded.configOptions)
                    resumed = true
                } catch is ACPHandshakeTimeoutError {
                    throw ACPHandshakeTimeoutError()
                } catch {
                    // The saved session no longer exists on the agent (e.g.
                    // "Resource not found"). Don't fail startup — fall back to a
                    // fresh session so the card stays usable.
                    eventSink(.status("Previous conversation could not be resumed; starting a new session."))
                }
            }

            if !resumed {
                let created = try await client.newSession(workingDirectory: workingDirectory, timeout: Self.handshakeTimeout)
                sessionId = created.sessionId
                eventSink(.sessionID(created.sessionId.value))
                emitSessionOptions(modes: created.modes, models: created.models, configOptions: created.configOptions)
            }
            eventSink(.status("Ready"))
        } catch {
            // Kill the (possibly hung) agent process so it can't linger after a
            // failed handshake.
            await client.terminate()
            // The agent process exits before/around `initialize` when something
            // is wrong with the command itself (bad path, corrupted npx cache,
            // missing dependency). The swift-acp Client discards the agent's
            // stderr, so the raw error here is opaque ("exit code 254"). Probe
            // the same command to recover its stderr and surface it.
            let diagnostics = await Self.captureStartupStderr(
                configuration: configuration,
                workingDirectory: workingDirectory,
                environment: launchEnvironment
            )
            if diagnostics.isEmpty {
                eventSink(.error(error.localizedDescription))
            } else {
                eventSink(.error("\(error.localizedDescription)\n\n\(configuration.client.name) output:\n\(diagnostics)"))
            }
            eventSink(.status("Failed"))
        }
    }

    public func send(_ text: String, attachments: [ACPAgentPromptAttachment] = []) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return }
        await start()
        guard let sessionId else {
            eventSink(.error("No ACP session is available."))
            return
        }

        busy = true
        eventSink(.busy(true))
        eventSink(.userText(Self.userTranscriptText(text: trimmed, attachments: attachments)))
        do {
            var content: [ContentBlock] = []
            if !trimmed.isEmpty {
                content.append(.text(TextContent(text: trimmed)))
            }
            for attachment in attachments {
                content.append(
                    .resourceLink(
                        ResourceLinkContent(
                            uri: URL(fileURLWithPath: attachment.path).absoluteString,
                            name: attachment.name,
                            title: attachment.name
                        )
                    )
                )
            }
            _ = try await client.sendPrompt(
                sessionId: sessionId,
                content: content
            )
        } catch {
            eventSink(.error(error.localizedDescription))
        }
        busy = false
        eventSink(.busy(false))
    }

    public func setMode(_ modeID: String) async {
        await start()
        guard let sessionId else { return }
        do {
            _ = try await client.setMode(sessionId: sessionId, modeId: modeID)
            eventSink(.mode(modeID))
        } catch {
            eventSink(.error(error.localizedDescription))
        }
    }

    public func setModel(_ modelID: String) async {
        await start()
        guard let sessionId else { return }
        do {
            _ = try await client.setModel(sessionId: sessionId, modelId: modelID)
            eventSink(.model(modelID))
        } catch {
            eventSink(.error(error.localizedDescription))
        }
    }

    public func setConfigOption(id: SessionConfigId, value: SessionConfigOptionValue) async {
        await start()
        guard let sessionId else { return }
        do {
            let response = try await client.setConfigOption(sessionId: sessionId, configId: id, value: value)
            eventSink(.configOptions(response.configOptions))
        } catch {
            eventSink(.error(error.localizedDescription))
        }
    }

    public func listPastConversations() async throws -> [ACPAgentPastConversation] {
        await start()

        var conversations: [ACPAgentPastConversation] = []
        var cursor: String?
        repeat {
            let response = try await client.listSessions(cwd: nil, cursor: cursor)
            conversations.append(contentsOf: response.sessions.map(ACPAgentPastConversation.init(session:)))
            cursor = response.nextCursor?.nilIfEmpty
        } while cursor != nil

        return Self.sortedPastConversations(conversations)
    }

    public static func listPastConversations(
        configuration: ACPAgentEntryConfiguration,
        workingDirectory: String
    ) async throws -> [ACPAgentPastConversation] {
        let client = Client()
        let eventSink: @Sendable (ACPAgentEvent) -> Void = { _ in }
        let permissionBroker = ACPPermissionBroker(eventSink: eventSink)
        let delegate = ACPHostDelegate(
            rootPath: workingDirectory,
            permissionBroker: permissionBroker,
            hostEnvironment: configuration.client.environment
        )

        do {
            await client.setDelegate(delegate)
            let launchEnvironment = await ACPAgentEnvironment.mergedEnvironment(
                customEnvironment: configuration.client.environment
            )
            try await client.launch(
                agentPath: ACPAgentEnvironment.resolvedExecutablePath(
                    configuration.client.executablePath,
                    environment: launchEnvironment
                ),
                arguments: configuration.client.arguments,
                workingDirectory: workingDirectory,
                environment: launchEnvironment
            )
            _ = try await client.initialize(
                capabilities: ClientCapabilities(
                    fs: FileSystemCapabilities(readTextFile: true, writeTextFile: true),
                    terminal: true
                ),
                clientInfo: ClientInfo(name: "cormac", title: "Cormac", version: "1.0")
            )

            var conversations: [ACPAgentPastConversation] = []
            var cursor: String?
            repeat {
                let response = try await client.listSessions(cwd: workingDirectory, cursor: cursor)
                conversations.append(contentsOf: response.sessions.map(ACPAgentPastConversation.init(session:)))
                cursor = response.nextCursor?.nilIfEmpty
            } while cursor != nil

            await client.terminate()
            return sortedPastConversations(conversations)
        } catch {
            await client.terminate()
            throw error
        }
    }

    public func cancel() async {
        guard let sessionId else { return }
        try? await client.cancelSession(sessionId: sessionId)
        busy = false
        eventSink(.busy(false))
        eventSink(.status("Cancelled"))
    }

    public func close() async {
        notificationTask?.cancel()
        // Wait for in-flight event processing to finish so no permission
        // request slips in between cancelAll() and client termination.
        await notificationTask?.value
        notificationTask = nil
        await permissionBroker.cancelAll()
        if let sessionId {
            _ = try? await client.closeSession(sessionId: sessionId)
        }
        await client.terminate()
    }

    public func resolvePermission(id: String, optionID: String?) async {
        await permissionBroker.resolvePermission(id: id, optionID: optionID)
    }

    /// Re-runs the configured agent command to recover the stderr it printed
    /// before exiting. Only invoked after `start()` has already failed, so the
    /// process under inspection is a fresh, short-lived launch that we feed an
    /// immediate EOF on stdin and bound with a timeout. Returns the trailing
    /// `maxBytes` of combined stderr/stdout, or an empty string if nothing
    /// useful was captured.
    private static func captureStartupStderr(
        configuration: ACPAgentEntryConfiguration,
        workingDirectory: String,
        environment: [String: String],
        maxBytes: Int = 8192,
        timeout: TimeInterval = 5
    ) async -> String {
        #if os(macOS)
        let executablePath = ACPAgentEnvironment.resolvedExecutablePath(
            configuration.client.executablePath,
            environment: environment
        )

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = configuration.client.arguments
        process.environment = environment
        process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory)

        let stderrPipe = Pipe()
        let stdoutPipe = Pipe()
        let stdinPipe = Pipe()
        process.standardError = stderrPipe
        process.standardOutput = stdoutPipe
        process.standardInput = stdinPipe

        do {
            try process.run()
        } catch {
            return "Could not launch \(executablePath): \(error.localizedDescription)"
        }

        // Signal EOF so a well-behaved agent shuts down promptly; misbehaving
        // ones are bounded by the timeout below.
        try? stdinPipe.fileHandleForWriting.close()

        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning && Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if process.isRunning {
            process.terminate()
            try? await Task.sleep(nanoseconds: 200_000_000)
        }

        let stderrData = (try? stderrPipe.fileHandleForReading.readToEnd()) ?? Data()
        let stdoutData = (try? stdoutPipe.fileHandleForReading.readToEnd()) ?? Data()
        try? stdinPipe.fileHandleForReading.close()

        let combined = !stderrData.isEmpty ? stderrData : stdoutData
        guard !combined.isEmpty else { return "" }

        let tail = combined.count > maxBytes ? combined.suffix(maxBytes) : combined
        let text = String(decoding: tail, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text
        #else
        return ""
        #endif
    }

    public func setAutoAcceptPermissions(_ enabled: Bool) async {
        await permissionBroker.setAutoAcceptPermissions(enabled)
    }

    public var isBusy: Bool { busy }

    private static func sortedPastConversations(_ conversations: [ACPAgentPastConversation]) -> [ACPAgentPastConversation] {
        conversations.sorted { lhs, rhs in
            switch (lhs.updatedAt, rhs.updatedAt) {
            case let (left?, right?):
                return left > right
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
    }

    private func emitSessionOptions(
        modes: ModesInfo?,
        models: ModelsInfo?,
        configOptions: [SessionConfigOption]?
    ) {
        if let modes {
            eventSink(.modes(modes))
            eventSink(.mode(modes.currentModeId))
        }
        if let models {
            eventSink(.models(models))
            eventSink(.model(models.currentModelId))
        }
        if let configOptions {
            eventSink(.configOptions(configOptions))
        }
    }

    private static func event(from update: SessionUpdate) -> ACPAgentEvent {
        switch update {
        case .userMessageChunk(let content):
            return .userText(text(from: content))
        case .agentMessageChunk(let content):
            return .agentText(text(from: content))
        case .agentThoughtChunk(let content):
            return .thoughtText(text(from: content))
        case .toolCall(let call):
            return .toolCall(call)
        case .toolCallUpdate(let details):
            return .toolUpdate(details)
        case .plan(let plan):
            return .plan(plan.entries.map { entry in
                "\(entry.status.rawValue): \(entry.content)"
            })
        case .availableCommandsUpdate:
            if let commands = update.availableCommands {
                return .availableCommands(commands)
            }
            return .status("Commands updated")
        case .currentModeUpdate(let modeId):
            return .mode(modeId)
        case .configOptionUpdate:
            if let configOptions = update.configOptions {
                return .configOptions(configOptions)
            }
            return .status("Configuration updated")
        case .sessionInfoUpdate(let info):
            if let title = info.title {
                return .sessionTitle(title)
            }
            return .status("Session updated")
        case .usageUpdate(let usage):
            var status = "Tokens \(usage.used)/\(usage.size)"
            if let cost = usage.cost {
                status += " · \(cost.amount) \(cost.currency)"
            }
            return .status(status)
        }
    }

    private static func text(from content: ContentBlock) -> String {
        switch content {
        case .text(let text):
            return text.text
        case .image:
            return "[image]"
        case .audio:
            return "[audio]"
        case .resourceLink(let link):
            return link.uri
        case .resource:
            return "[resource]"
        }
    }

    private static func userTranscriptText(text: String, attachments: [ACPAgentPromptAttachment]) -> String {
        guard !attachments.isEmpty else { return text }
        let attachmentLines = attachments.map { "- \($0.name) (\($0.path))" }.joined(separator: "\n")
        if text.isEmpty {
            return "Attachments:\n\(attachmentLines)"
        }
        return "\(text)\n\nAttachments:\n\(attachmentLines)"
    }
}

private extension ACPAgentPastConversation {
    init(session: SessionInfo) {
        self.init(
            sessionID: session.sessionId.value,
            title: session.title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? "Untitled conversation",
            cwd: session.cwd,
            updatedAt: session.updatedAt
        )
    }
}

actor ACPPermissionBroker {
    private let eventSink: @Sendable (ACPAgentEvent) -> Void
    private var pendingContinuations: [String: CheckedContinuation<String?, Never>] = [:]
    private var autoAcceptPermissions = false
    private var isClosed = false

    init(eventSink: @escaping @Sendable (ACPAgentEvent) -> Void) {
        self.eventSink = eventSink
    }

    func requestPermission(_ request: RequestPermissionRequest) async -> RequestPermissionResponse {
        // A request arriving after cancelAll() would otherwise park its
        // continuation in a broker nobody resolves anymore, hanging the agent.
        guard !isClosed else {
            return RequestPermissionResponse(outcome: PermissionOutcome(cancelled: true))
        }
        if autoAcceptPermissions {
            if let optionID = Self.autoAcceptOptionID(in: request.options) {
                return RequestPermissionResponse(outcome: PermissionOutcome(optionId: optionID))
            }
            return RequestPermissionResponse(outcome: PermissionOutcome(cancelled: true))
        }
        let permission = ACPAgentPermissionRequest(request: request)
        let selectedOptionID = await withCheckedContinuation { continuation in
            pendingContinuations[permission.id] = continuation
            eventSink(.permissionRequest(permission))
        }
        if let selectedOptionID {
            return RequestPermissionResponse(outcome: PermissionOutcome(optionId: selectedOptionID))
        }
        return RequestPermissionResponse(outcome: PermissionOutcome(cancelled: true))
    }

    func setAutoAcceptPermissions(_ enabled: Bool) {
        autoAcceptPermissions = enabled
    }

    func resolvePermission(id: String, optionID: String?) {
        guard let continuation = pendingContinuations.removeValue(forKey: id) else { return }
        continuation.resume(returning: optionID)
        eventSink(.permissionResolved(id))
    }

    func cancelAll() {
        isClosed = true
        let continuations = pendingContinuations
        pendingContinuations.removeAll()
        for (id, continuation) in continuations {
            continuation.resume(returning: nil)
            eventSink(.permissionResolved(id))
        }
    }

    private static func autoAcceptOptionID(in options: [PermissionOption]) -> String? {
        let allowing = options.filter { option in
            isAllowingOption(option)
        }
        let candidates = allowing.isEmpty ? options.filter { !isRejectingOption($0) } : allowing
        return candidates.first { option in
            let text = optionText(option)
            return !text.contains("always") && !text.contains("session")
        }?.optionId ?? candidates.first?.optionId
    }

    private static func isAllowingOption(_ option: PermissionOption) -> Bool {
        let text = optionText(option)
        return text.contains("allow")
            || text.contains("approve")
            || text.contains("accept")
            || text.contains("permit")
            || text.contains("continue")
            || text.contains("proceed")
            || text.contains("confirm")
            || text.contains("yes")
            || text.contains("ok")
    }

    private static func isRejectingOption(_ option: PermissionOption) -> Bool {
        let text = optionText(option)
        return text.contains("reject") || text.contains("deny") || text.contains("cancel") || text.contains("no")
    }

    private static func optionText(_ option: PermissionOption) -> String {
        "\(option.kind) \(option.name)".lowercased()
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

private extension ACPAgentPermissionRequest {
    init(request: RequestPermissionRequest) {
        let title = request.toolCall.title ?? request.toolCall.kind?.rawValue ?? "Permission required"
        self.init(
            id: request.toolCall.toolCallId,
            title: title,
            detail: Self.detail(from: request.toolCall),
            risk: request.toolCall.status?.rawValue,
            cwd: nil,
            command: Self.command(from: request.toolCall),
            options: request.options.map {
                ACPAgentPermissionOption(kind: $0.kind, name: $0.name, optionID: $0.optionId)
            }
        )
    }

    private static func detail(from toolCall: ToolCallUpdate) -> String {
        var parts: [String] = []
        if let kind = toolCall.kind?.rawValue {
            parts.append("Kind: \(kind)")
        }
        if let status = toolCall.status?.rawValue {
            parts.append("Status: \(status)")
        }
        let contentText = toolCall.content.compactMap(\.displayText).joined(separator: "\n")
        if !contentText.isEmpty {
            parts.append(contentText)
        }
        if let rawInput = toolCall.rawInput?.value {
            parts.append(String(describing: rawInput))
        }
        return parts.isEmpty ? "The agent is requesting permission to continue." : parts.joined(separator: "\n")
    }

    private static func command(from toolCall: ToolCallUpdate) -> [String] {
        if toolCall.kind == .execute {
            if let title = toolCall.title, !title.isEmpty {
                return [title]
            }
            let contentText = toolCall.content.compactMap(\.displayText).joined(separator: "\n")
            if !contentText.isEmpty {
                return [contentText]
            }
        }
        return []
    }
}

struct ACPHandshakeTimeoutError: LocalizedError {
    var errorDescription: String? {
        "The agent did not respond while starting up. It may be stuck during initialization (for example, a slow or misbehaving startup hook)."
    }
}

private actor ACPHostDelegate: ClientDelegate {
    private let pathGuard: ACPWorkspacePathGuard
    private var rootPath: String { pathGuard.rootPath }
    private let permissionBroker: ACPPermissionBroker
    private let hostEnvironment: [String: String]
    private let fs = FileSystemDelegate()
    #if os(macOS)
    private let terminal = TerminalDelegate()
    #endif

    init(rootPath: String, permissionBroker: ACPPermissionBroker, hostEnvironment: [String: String]) {
        self.pathGuard = ACPWorkspacePathGuard(rootPath: rootPath)
        self.permissionBroker = permissionBroker
        self.hostEnvironment = hostEnvironment
    }

    func handleFileReadRequest(_ path: String, sessionId: String, line: Int?, limit: Int?) async throws -> ReadTextFileResponse {
        let allowed = try pathGuard.validated(path)
        return try await fs.handleFileReadRequest(allowed, sessionId: sessionId, line: line, limit: limit)
    }

    func handleFileWriteRequest(_ path: String, content: String, sessionId: String) async throws -> WriteTextFileResponse {
        let allowed = try pathGuard.validated(path)
        return try await fs.handleFileWriteRequest(allowed, content: content, sessionId: sessionId)
    }

    func handleTerminalCreate(command: String, sessionId: String, args: [String]?, cwd: String?, env: [EnvVariable]?, outputByteLimit: Int?) async throws -> CreateTerminalResponse {
        let cwd = try cwd.map { try pathGuard.validated($0) }
        #if os(macOS)
        let mergedEnv = await mergedTerminalEnvironment(env)
        return try await terminal.handleTerminalCreate(
            command: resolvedHostCommand(command),
            sessionId: sessionId,
            args: args,
            cwd: cwd ?? rootPath,
            env: mergedEnv,
            outputByteLimit: outputByteLimit
        )
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }

    func handleTerminalOutput(terminalId: TerminalId, sessionId: String) async throws -> TerminalOutputResponse {
        #if os(macOS)
        return try await terminal.handleTerminalOutput(terminalId: terminalId, sessionId: sessionId)
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }

    func handleTerminalWaitForExit(terminalId: TerminalId, sessionId: String) async throws -> WaitForExitResponse {
        #if os(macOS)
        return try await terminal.handleTerminalWaitForExit(terminalId: terminalId, sessionId: sessionId)
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }

    func handleTerminalKill(terminalId: TerminalId, sessionId: String) async throws -> KillTerminalResponse {
        #if os(macOS)
        return try await terminal.handleTerminalKill(terminalId: terminalId, sessionId: sessionId)
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }

    func handleTerminalRelease(terminalId: TerminalId, sessionId: String) async throws -> ReleaseTerminalResponse {
        #if os(macOS)
        return try await terminal.handleTerminalRelease(terminalId: terminalId, sessionId: sessionId)
        #else
        throw CocoaError(.featureUnsupported)
        #endif
    }

    func handlePermissionRequest(request: RequestPermissionRequest) async throws -> RequestPermissionResponse {
        await permissionBroker.requestPermission(request)
    }

    private func mergedTerminalEnvironment(_ env: [EnvVariable]?) async -> [EnvVariable]? {
        var merged = await ACPAgentEnvironment.mergedEnvironment(customEnvironment: hostEnvironment)
        for envVar in env ?? [] {
            ACPAgentEnvironment.merge(name: envVar.name, value: envVar.value, into: &merged)
        }
        guard !merged.isEmpty else { return env }
        return merged
            .sorted { $0.key < $1.key }
            .map { EnvVariable(name: $0.key, value: $0.value) }
    }

    private func resolvedHostCommand(_ command: String) -> String {
        guard ["cormac", "cormac-browser", "cormac-action", "cedit"].contains(command),
              let bin = hostEnvironment["CORMAC_CONTROL_BIN"]?.nilIfEmpty else {
            return command
        }
        let candidate = URL(fileURLWithPath: bin, isDirectory: true).appendingPathComponent(command).path
        return FileManager.default.isExecutableFile(atPath: candidate) ? candidate : command
    }
}

enum ACPAgentEnvironment {
    static func mergedEnvironment(customEnvironment: [String: String]) async -> [String: String] {
        #if os(macOS)
        var environment = await ShellEnvironment.loadUserShellEnvironmentAsync()
        #else
        var environment = ProcessInfo.processInfo.environment
        #endif

        merge(customEnvironment: customEnvironment, into: &environment)
        #if os(macOS)
        ACPHookSuppression.apply(to: &environment)
        #endif
        return environment
    }

    static func resolvedExecutablePath(
        _ executablePath: String,
        environment: [String: String],
        fileManager: FileManager = .default
    ) -> String {
        let trimmed = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return executablePath }
        guard !trimmed.contains("/") else {
            return (trimmed as NSString).expandingTildeInPath
        }

        for directory in executableSearchDirectories(environment: environment) {
            let candidate = URL(fileURLWithPath: directory, isDirectory: true)
                .appendingPathComponent(trimmed)
                .path
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }

        return executablePath
    }

    static func merge(customEnvironment: [String: String], into environment: inout [String: String]) {
        for (key, value) in customEnvironment {
            merge(name: key, value: value, into: &environment)
        }
    }

    static func merge(name: String, value: String, into environment: inout [String: String]) {
        if name == "PATH", let basePath = environment["PATH"], !basePath.isEmpty {
            environment[name] = pathByPrependingCustomEntries(from: value, to: basePath)
        } else {
            environment[name] = value
        }
    }

    private static func executableSearchDirectories(environment: [String: String]) -> [String] {
        let fallbackPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        var seen = Set<String>()
        var result: [String] = []

        for entry in pathEntries(environment["PATH"] ?? fallbackPath) + pathEntries(fallbackPath) {
            let expanded = (entry as NSString).expandingTildeInPath
            guard seen.insert(expanded).inserted else { continue }
            result.append(expanded)
        }

        return result
    }

    private static func pathByPrependingCustomEntries(from customPath: String, to basePath: String) -> String {
        let appPathEntries = Set(pathEntries(ProcessInfo.processInfo.environment["PATH"] ?? ""))
        let customEntries = pathEntries(customPath).filter { !appPathEntries.contains($0) }
        guard !customEntries.isEmpty else { return basePath }
        return pathByPrepending(customEntries, to: basePath)
    }

    private static func pathByPrepending(_ prefixes: [String], to basePath: String) -> String {
        var seen = Set<String>()
        var result: [String] = []

        for entry in prefixes + pathEntries(basePath) where !seen.contains(entry) {
            seen.insert(entry)
            result.append(entry)
        }

        return result.joined(separator: ":")
    }

    private static func pathEntries(_ path: String) -> [String] {
        path
            .split(separator: ":", omittingEmptySubsequences: true)
            .map(String.init)
    }
}
