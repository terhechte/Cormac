import ACP
import ACPModel
import Foundation

public enum ACPAgentEvent: Sendable {
    case status(String)
    case userText(String)
    case agentText(String)
    case thoughtText(String)
    case toolCall(id: String, title: String, status: String?)
    case toolUpdate(id: String, title: String?, status: String?)
    case plan([String])
    case mode(String)
    case model(String)
    case error(String)
    case busy(Bool)
    case sessionID(String)
}

public actor ACPAgentSessionController {
    private let configuration: ACPAgentEntryConfiguration
    private let workingDirectory: String
    private let client = Client()
    private let delegate: ACPHostDelegate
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
        self.delegate = ACPHostDelegate(rootPath: workingDirectory)
    }

    public func start() async {
        guard !started else { return }
        started = true
        eventSink(.status("Starting \(configuration.client.name)…"))
        do {
            await client.setDelegate(delegate)
            try await client.launch(
                agentPath: configuration.client.executablePath,
                arguments: configuration.client.arguments,
                workingDirectory: workingDirectory,
                environment: configuration.client.environment.isEmpty ? nil : configuration.client.environment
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

            let capabilities = ClientCapabilities(
                fs: FileSystemCapabilities(readTextFile: true, writeTextFile: true),
                terminal: true
            )
            _ = try await client.initialize(
                capabilities: capabilities,
                clientInfo: ClientInfo(name: "cormac", title: "Cormac", version: "1.0")
            )

            if let existing = configuration.sessionID, !existing.isEmpty {
                let loaded = try await client.loadSession(sessionId: SessionId(existing), cwd: workingDirectory)
                sessionId = loaded.sessionId ?? SessionId(existing)
                eventSink(.sessionID((loaded.sessionId ?? SessionId(existing)).value))
            } else {
                let created = try await client.newSession(workingDirectory: workingDirectory)
                sessionId = created.sessionId
                eventSink(.sessionID(created.sessionId.value))
                if let modes = created.modes { eventSink(.mode(modes.currentModeId)) }
                if let models = created.models { eventSink(.model(models.currentModelId)) }
            }
            eventSink(.status("Ready"))
        } catch {
            eventSink(.error(error.localizedDescription))
            eventSink(.status("Failed"))
        }
    }

    public func send(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        await start()
        guard let sessionId else {
            eventSink(.error("No ACP session is available."))
            return
        }

        busy = true
        eventSink(.busy(true))
        eventSink(.userText(trimmed))
        do {
            _ = try await client.sendPrompt(
                sessionId: sessionId,
                content: [.text(TextContent(text: trimmed))]
            )
        } catch {
            eventSink(.error(error.localizedDescription))
        }
        busy = false
        eventSink(.busy(false))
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
        notificationTask = nil
        if let sessionId {
            _ = try? await client.closeSession(sessionId: sessionId)
        }
        await client.terminate()
    }

    public var isBusy: Bool { busy }

    private static func event(from update: SessionUpdate) -> ACPAgentEvent {
        switch update {
        case .userMessageChunk(let content):
            return .userText(text(from: content))
        case .agentMessageChunk(let content):
            return .agentText(text(from: content))
        case .agentThoughtChunk(let content):
            return .thoughtText(text(from: content))
        case .toolCall(let call):
            return .toolCall(
                id: call.toolCallId,
                title: call.title ?? call.kind?.rawValue ?? "Tool call",
                status: call.status?.rawValue
            )
        case .toolCallUpdate(let details):
            return .toolUpdate(
                id: details.toolCallId,
                title: details.title,
                status: details.status?.rawValue
            )
        case .plan(let plan):
            return .plan(plan.entries.map { entry in
                "\(entry.status.rawValue): \(entry.content)"
            })
        case .availableCommandsUpdate:
            return .status("Commands updated")
        case .currentModeUpdate(let modeId):
            return .mode(modeId)
        case .configOptionUpdate:
            return .status("Configuration updated")
        case .sessionInfoUpdate(let info):
            if let title = info.title {
                return .status(title)
            }
            return .status("Session updated")
        case .usageUpdate(let usage):
            return .status("Tokens \(usage.used)/\(usage.size)")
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
}

private actor ACPHostDelegate: ClientDelegate {
    private let rootPath: String
    private let fs = FileSystemDelegate()
    #if os(macOS)
    private let terminal = TerminalDelegate()
    #endif

    init(rootPath: String) {
        self.rootPath = URL(fileURLWithPath: rootPath).standardizedFileURL.path
    }

    func handleFileReadRequest(_ path: String, sessionId: String, line: Int?, limit: Int?) async throws -> ReadTextFileResponse {
        try ensureAllowed(path)
        return try await fs.handleFileReadRequest(path, sessionId: sessionId, line: line, limit: limit)
    }

    func handleFileWriteRequest(_ path: String, content: String, sessionId: String) async throws -> WriteTextFileResponse {
        try ensureAllowed(path)
        return try await fs.handleFileWriteRequest(path, content: content, sessionId: sessionId)
    }

    func handleTerminalCreate(command: String, sessionId: String, args: [String]?, cwd: String?, env: [EnvVariable]?, outputByteLimit: Int?) async throws -> CreateTerminalResponse {
        if let cwd { try ensureAllowed(cwd) }
        #if os(macOS)
        return try await terminal.handleTerminalCreate(command: command, sessionId: sessionId, args: args, cwd: cwd ?? rootPath, env: env, outputByteLimit: outputByteLimit)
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
        if let option = request.options.first(where: { option in
            let text = "\(option.kind) \(option.name)".lowercased()
            return text.contains("allow") || text.contains("approve")
        }) {
            return RequestPermissionResponse(outcome: PermissionOutcome(optionId: option.optionId))
        }
        return RequestPermissionResponse(outcome: PermissionOutcome(cancelled: true))
    }

    private func ensureAllowed(_ path: String) throws {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        guard standardized == rootPath || standardized.hasPrefix(rootPath + "/") else {
            throw CocoaError(.fileReadNoPermission)
        }
    }
}
