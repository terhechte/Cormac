import Foundation

public enum ConversationRole: String, Codable, Hashable, Sendable {
    case user
    case assistant
    case system
}

public struct ConversationMessage: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var role: ConversationRole
    public var text: String
    public var createdAt: Date

    public init(id: UUID = UUID(), role: ConversationRole, text: String, createdAt: Date = Date()) {
        self.id = id
        self.role = role
        self.text = text
        self.createdAt = createdAt
    }
}

public enum ConversationLogLevel: String, Codable, Hashable, Sendable {
    case debug
    case info
    case warning
    case error
}

public struct ConversationActionCard: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var method: String
    public var title: String
    public var detail: String
    public var itemID: String?
    public var itemType: String?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        method: String,
        title: String,
        detail: String,
        itemID: String? = nil,
        itemType: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.method = method
        self.title = title
        self.detail = detail
        self.itemID = itemID
        self.itemType = itemType
        self.createdAt = createdAt
    }
}

public struct ConversationCommandOutputPreview: Hashable, Sendable, Codable {
    public struct Line: Identifiable, Hashable, Sendable, Codable {
        public var id: String
        public var level: ConversationLogLevel
        public var text: String

        public init(id: String = UUID().uuidString, level: ConversationLogLevel, text: String) {
            self.id = id
            self.level = level
            self.text = text
        }
    }

    public var lines: [Line]
    public var totalLineCount: Int
    public var isTruncated: Bool

    public init(lines: [Line], totalLineCount: Int? = nil, isTruncated: Bool = false) {
        self.lines = lines
        self.totalLineCount = totalLineCount ?? lines.count
        self.isTruncated = isTruncated
    }
}

public struct ConversationMilestoneCounts: Hashable, Sendable, Codable {
    public var reasoning: Int
    public var commandExecution: Int
    public var warnings: Int
    public var errors: Int

    public init(reasoning: Int = 0, commandExecution: Int = 0, warnings: Int = 0, errors: Int = 0) {
        self.reasoning = reasoning
        self.commandExecution = commandExecution
        self.warnings = warnings
        self.errors = errors
    }

    public var hasAny: Bool {
        reasoning > 0 || commandExecution > 0 || warnings > 0 || errors > 0
    }
}

public struct ConversationLiveActivity: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var userPreview: String
    public var assistantPreview: String
    public var latestActionTitle: String
    public var actions: [ConversationActionCard]
    public var milestoneCounts: ConversationMilestoneCounts
    public var commandOutputPreview: ConversationCommandOutputPreview?

    public init(
        id: UUID = UUID(),
        userPreview: String = "",
        assistantPreview: String = "",
        latestActionTitle: String = "Working",
        actions: [ConversationActionCard] = [],
        milestoneCounts: ConversationMilestoneCounts = ConversationMilestoneCounts(),
        commandOutputPreview: ConversationCommandOutputPreview? = nil
    ) {
        self.id = id
        self.userPreview = userPreview
        self.assistantPreview = assistantPreview
        self.latestActionTitle = latestActionTitle
        self.actions = actions
        self.milestoneCounts = milestoneCounts
        self.commandOutputPreview = commandOutputPreview
    }
}

public struct ConversationTurnSummary: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var actions: [ConversationActionCard]
    public var hiddenActionCount: Int
    public var milestoneCounts: ConversationMilestoneCounts
    public var isFailure: Bool
    public var duration: TimeInterval

    public init(
        id: UUID = UUID(),
        actions: [ConversationActionCard],
        hiddenActionCount: Int = 0,
        milestoneCounts: ConversationMilestoneCounts = ConversationMilestoneCounts(),
        isFailure: Bool = false,
        duration: TimeInterval
    ) {
        self.id = id
        self.actions = actions
        self.hiddenActionCount = hiddenActionCount
        self.milestoneCounts = milestoneCounts
        self.isFailure = isFailure
        self.duration = duration
    }
}

public enum ConversationTranscriptRow: Identifiable, Hashable, Sendable, Codable {
    case message(ConversationMessage)
    case action(ConversationActionCard)
    case liveActivity(ConversationLiveActivity)
    case turnSummary(ConversationTurnSummary)

    public var id: String {
        switch self {
        case let .message(message):
            "message:\(message.id.uuidString)"
        case let .action(action):
            "action:\(action.id.uuidString)"
        case let .liveActivity(activity):
            "live-activity:\(activity.id.uuidString)"
        case let .turnSummary(summary):
            "turn-summary:\(summary.id.uuidString)"
        }
    }
}

public enum ConversationSurfaceState: Hashable, Sendable, Codable {
    case idle
    case loading
    case failed(String)
    case loaded([ConversationTranscriptRow])
}

public struct ConversationSkill: Identifiable, Hashable, Sendable, Codable {
    public var id: String
    public var name: String
    public var description: String
    public var isEnabled: Bool

    public init(id: String, name: String, description: String, isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.description = description
        self.isEnabled = isEnabled
    }
}

public struct ConversationAttachment: Identifiable, Hashable, Sendable, Codable {
    public enum Kind: String, Codable, Hashable, Sendable {
        case file
        case image
    }

    public var id: UUID
    public var name: String
    public var path: String
    public var kind: Kind

    public init(id: UUID = UUID(), name: String, path: String, kind: Kind = .file) {
        self.id = id
        self.name = name
        self.path = path
        self.kind = kind
    }
}

public enum ConversationReasoningEffort: String, CaseIterable, Codable, Hashable, Sendable {
    case low
    case medium
    case high
    case xhigh

    public var title: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .xhigh: "Extra high"
        }
    }
}

public enum ConversationWebSearchMode: String, CaseIterable, Codable, Hashable, Sendable {
    case standard
    case live
    case off

    public var title: String {
        switch self {
        case .standard: "Standard"
        case .live: "Live web"
        case .off: "Web off"
        }
    }
}

public enum ConversationMemoryMode: String, CaseIterable, Codable, Hashable, Sendable {
    case automatic
    case off
    case summariesOnly
    case summariesAndKeyFacts

    public var title: String {
        switch self {
        case .automatic: "Auto"
        case .off: "Off"
        case .summariesOnly: "Summaries"
        case .summariesAndKeyFacts: "Summaries + facts"
        }
    }
}

public enum ConversationSandboxMode: String, CaseIterable, Codable, Hashable, Sendable {
    case readOnly = "read-only"
    case workspaceWrite = "workspace-write"
    case dangerFullAccess = "danger-full-access"

    public var title: String {
        switch self {
        case .readOnly: "Read-only"
        case .workspaceWrite: "Workspace-write"
        case .dangerFullAccess: "Danger full access"
        }
    }
}

public enum ConversationApprovalPolicy: String, CaseIterable, Codable, Hashable, Sendable {
    case untrusted
    case onRequest = "on-request"
    case never

    public var title: String {
        switch self {
        case .untrusted: "Untrusted"
        case .onRequest: "On request"
        case .never: "Never"
        }
    }
}

public struct ConversationSafetySettings: Hashable, Sendable, Codable {
    public var sandboxMode: ConversationSandboxMode
    public var approvalPolicy: ConversationApprovalPolicy
    public var networkAccess: Bool
    public var webSearch: ConversationWebSearchMode

    public init(
        sandboxMode: ConversationSandboxMode = .readOnly,
        approvalPolicy: ConversationApprovalPolicy = .untrusted,
        networkAccess: Bool = false,
        webSearch: ConversationWebSearchMode = .standard
    ) {
        self.sandboxMode = sandboxMode
        self.approvalPolicy = approvalPolicy
        self.networkAccess = networkAccess
        self.webSearch = webSearch
    }
}

public struct ConversationFileChange: Identifiable, Hashable, Sendable, Codable {
    public var id: UUID
    public var path: String
    public var kind: String
    public var diff: String?

    public init(id: UUID = UUID(), path: String, kind: String, diff: String? = nil) {
        self.id = id
        self.path = path
        self.kind = kind
        self.diff = diff
    }
}

public enum ConversationApprovalKind: String, Codable, Hashable, Sendable {
    case command
    case fileChange
    case network
    case tool
    case computerAction
    case permissionRecovery
    case unknown
}

public struct ConversationApprovalRequest: Identifiable, Hashable, Sendable, Codable {
    public var id: String
    public var kind: ConversationApprovalKind
    public var title: String
    public var reason: String
    public var detail: String
    public var risk: String?
    public var cwd: String?
    public var command: [String]
    public var changes: [ConversationFileChange]
    public var providerDisplayName: String?
    public var confirmLabel: String
    public var allowSessionApproval: Bool

    public init(
        id: String = UUID().uuidString,
        kind: ConversationApprovalKind,
        title: String = "Approval Required",
        reason: String,
        detail: String = "",
        risk: String? = nil,
        cwd: String? = nil,
        command: [String] = [],
        changes: [ConversationFileChange] = [],
        providerDisplayName: String? = nil,
        confirmLabel: String = "Approve Once",
        allowSessionApproval: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.reason = reason
        self.detail = detail
        self.risk = risk
        self.cwd = cwd
        self.command = command
        self.changes = changes
        self.providerDisplayName = providerDisplayName
        self.confirmLabel = confirmLabel
        self.allowSessionApproval = allowSessionApproval
    }
}

public struct ConversationGuardrailNotice: Identifiable, Hashable, Sendable, Codable {
    public enum Tone: String, Codable, Hashable, Sendable {
        case info
        case warning
        case danger
    }

    public var id: UUID
    public var title: String
    public var message: String
    public var remediationSteps: [String]
    public var tone: Tone

    public init(
        id: UUID = UUID(),
        title: String,
        message: String,
        remediationSteps: [String] = [],
        tone: Tone = .warning
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.remediationSteps = remediationSteps
        self.tone = tone
    }
}

public struct ConversationExtensionItem: Identifiable, Hashable, Sendable, Codable {
    public var id: String
    public var title: String
    public var subtitle: String?
    public var symbolName: String
    public var isSelected: Bool

    public init(id: String, title: String, subtitle: String? = nil, symbolName: String, isSelected: Bool = false) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.isSelected = isSelected
    }
}

public enum ConversationTranscriptDetailLevel: String, CaseIterable, Codable, Hashable, Sendable {
    case chat
    case balanced
    case detailed
}

public struct ConversationViewState: Hashable, Sendable {
    public var surface: ConversationSurfaceState
    public var composerText: String
    public var composerFocusRequestID: UUID?
    public var composerPlaceholder: String
    public var isComposerVimEnabled: Bool
    public var attachments: [ConversationAttachment]
    public var mentionSuggestions: [ConversationPathMentionSuggestion]
    public var isMentionAutocompleteActive: Bool
    public var skillSuggestions: [ConversationSkill]
    public var isSkillAutocompleteActive: Bool
    public var selectedModelID: String
    public var selectedModelDisplayName: String
    public var runtimeDefaultModelDisplayName: String?
    public var featuredModelIDs: [String]
    public var overflowModelIDs: [String]
    public var reasoningEffort: ConversationReasoningEffort
    public var availableReasoningEfforts: [ConversationReasoningEffort]
    public var webSearchMode: ConversationWebSearchMode
    public var availableWebSearchModes: [ConversationWebSearchMode]
    public var memoryMode: ConversationMemoryMode
    public var safetySettings: ConversationSafetySettings
    public var pendingApproval: ConversationApprovalRequest?
    public var guardrailNotice: ConversationGuardrailNotice?
    public var reviewChanges: [ConversationFileChange]
    public var pendingModReview: ConversationModReview?
    public var extensionItems: [ConversationExtensionItem]
    public var isExtensionRailVisible: Bool
    public var transcriptDetailLevel: ConversationTranscriptDetailLevel
    public var statusMessage: String?
    public var isBusy: Bool
    public var allowsExternalMarkdownContent: Bool
    public var projectPath: String?
    public var isProjectTrusted: Bool

    public init(
        surface: ConversationSurfaceState = .idle,
        composerText: String = "",
        composerFocusRequestID: UUID? = nil,
        composerPlaceholder: String = "Message your agent…",
        isComposerVimEnabled: Bool = false,
        attachments: [ConversationAttachment] = [],
        mentionSuggestions: [ConversationPathMentionSuggestion] = [],
        isMentionAutocompleteActive: Bool = false,
        skillSuggestions: [ConversationSkill] = [],
        isSkillAutocompleteActive: Bool = false,
        selectedModelID: String = "",
        selectedModelDisplayName: String = "Runtime default",
        runtimeDefaultModelDisplayName: String? = nil,
        featuredModelIDs: [String] = [],
        overflowModelIDs: [String] = [],
        reasoningEffort: ConversationReasoningEffort = .medium,
        availableReasoningEfforts: [ConversationReasoningEffort] = ConversationReasoningEffort.allCases,
        webSearchMode: ConversationWebSearchMode = .standard,
        availableWebSearchModes: [ConversationWebSearchMode] = ConversationWebSearchMode.allCases,
        memoryMode: ConversationMemoryMode = .automatic,
        safetySettings: ConversationSafetySettings = ConversationSafetySettings(),
        pendingApproval: ConversationApprovalRequest? = nil,
        guardrailNotice: ConversationGuardrailNotice? = nil,
        reviewChanges: [ConversationFileChange] = [],
        pendingModReview: ConversationModReview? = nil,
        extensionItems: [ConversationExtensionItem] = [],
        isExtensionRailVisible: Bool = false,
        transcriptDetailLevel: ConversationTranscriptDetailLevel = .balanced,
        statusMessage: String? = nil,
        isBusy: Bool = false,
        allowsExternalMarkdownContent: Bool = false,
        projectPath: String? = nil,
        isProjectTrusted: Bool = false
    ) {
        self.surface = surface
        self.composerText = composerText
        self.composerFocusRequestID = composerFocusRequestID
        self.composerPlaceholder = composerPlaceholder
        self.isComposerVimEnabled = isComposerVimEnabled
        self.attachments = attachments
        self.mentionSuggestions = mentionSuggestions
        self.isMentionAutocompleteActive = isMentionAutocompleteActive
        self.skillSuggestions = skillSuggestions
        self.isSkillAutocompleteActive = isSkillAutocompleteActive
        self.selectedModelID = selectedModelID
        self.selectedModelDisplayName = selectedModelDisplayName
        self.runtimeDefaultModelDisplayName = runtimeDefaultModelDisplayName
        self.featuredModelIDs = featuredModelIDs
        self.overflowModelIDs = overflowModelIDs
        self.reasoningEffort = reasoningEffort
        self.availableReasoningEfforts = availableReasoningEfforts
        self.webSearchMode = webSearchMode
        self.availableWebSearchModes = availableWebSearchModes
        self.memoryMode = memoryMode
        self.safetySettings = safetySettings
        self.pendingApproval = pendingApproval
        self.guardrailNotice = guardrailNotice
        self.reviewChanges = reviewChanges
        self.pendingModReview = pendingModReview
        self.extensionItems = extensionItems
        self.isExtensionRailVisible = isExtensionRailVisible
        self.transcriptDetailLevel = transcriptDetailLevel
        self.statusMessage = statusMessage
        self.isBusy = isBusy
        self.allowsExternalMarkdownContent = allowsExternalMarkdownContent
        self.projectPath = projectPath
        self.isProjectTrusted = isProjectTrusted
    }
}

public struct ConversationModReview: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var reason: String
    public var changes: [ConversationFileChange]
    public var canRevert: Bool

    public init(id: UUID = UUID(), reason: String, changes: [ConversationFileChange], canRevert: Bool = true) {
        self.id = id
        self.reason = reason
        self.changes = changes
        self.canRevert = canRevert
    }
}

@MainActor
public struct ConversationViewActions {
    public var submit: () -> Void
    public var composerTextChanged: (String) -> Void
    public var retryLoad: () -> Void
    public var attachFiles: () -> Void
    public var insertMemory: () -> Void
    public var removeAttachment: (ConversationAttachment.ID) -> Void
    public var selectMentionSuggestion: (ConversationPathMentionSuggestion) -> Void
    public var selectSkillSuggestion: (ConversationSkill) -> Void
    public var setModel: (String) -> Void
    public var setCustomModel: (String) -> Void
    public var setReasoningEffort: (ConversationReasoningEffort) -> Void
    public var setWebSearchMode: (ConversationWebSearchMode) -> Void
    public var setMemoryMode: (ConversationMemoryMode) -> Void
    public var setSafetySettings: (ConversationSafetySettings) -> Void
    public var declineApproval: (ConversationApprovalRequest) -> Void
    public var approveOnce: (ConversationApprovalRequest) -> Void
    public var approveForSession: (ConversationApprovalRequest) -> Void
    public var dismissGuardrail: (ConversationGuardrailNotice) -> Void
    public var openGuardrailSettings: (ConversationGuardrailNotice) -> Void
    public var openReviewChanges: () -> Void
    public var acceptReviewChanges: () -> Void
    public var revertReviewChanges: () -> Void
    public var closeReviewChanges: () -> Void
    public var acceptModReview: (ConversationModReview) -> Void
    public var revertModReview: (ConversationModReview) -> Void
    public var openSkillsAndExtensions: () -> Void
    public var selectExtensionItem: (ConversationExtensionItem) -> Void
    public var toggleExtensionRail: () -> Void
    public var revealTranscript: () -> Void

    public init(
        submit: @escaping () -> Void = {},
        composerTextChanged: @escaping (String) -> Void = { _ in },
        retryLoad: @escaping () -> Void = {},
        attachFiles: @escaping () -> Void = {},
        insertMemory: @escaping () -> Void = {},
        removeAttachment: @escaping (ConversationAttachment.ID) -> Void = { _ in },
        selectMentionSuggestion: @escaping (ConversationPathMentionSuggestion) -> Void = { _ in },
        selectSkillSuggestion: @escaping (ConversationSkill) -> Void = { _ in },
        setModel: @escaping (String) -> Void = { _ in },
        setCustomModel: @escaping (String) -> Void = { _ in },
        setReasoningEffort: @escaping (ConversationReasoningEffort) -> Void = { _ in },
        setWebSearchMode: @escaping (ConversationWebSearchMode) -> Void = { _ in },
        setMemoryMode: @escaping (ConversationMemoryMode) -> Void = { _ in },
        setSafetySettings: @escaping (ConversationSafetySettings) -> Void = { _ in },
        declineApproval: @escaping (ConversationApprovalRequest) -> Void = { _ in },
        approveOnce: @escaping (ConversationApprovalRequest) -> Void = { _ in },
        approveForSession: @escaping (ConversationApprovalRequest) -> Void = { _ in },
        dismissGuardrail: @escaping (ConversationGuardrailNotice) -> Void = { _ in },
        openGuardrailSettings: @escaping (ConversationGuardrailNotice) -> Void = { _ in },
        openReviewChanges: @escaping () -> Void = {},
        acceptReviewChanges: @escaping () -> Void = {},
        revertReviewChanges: @escaping () -> Void = {},
        closeReviewChanges: @escaping () -> Void = {},
        acceptModReview: @escaping (ConversationModReview) -> Void = { _ in },
        revertModReview: @escaping (ConversationModReview) -> Void = { _ in },
        openSkillsAndExtensions: @escaping () -> Void = {},
        selectExtensionItem: @escaping (ConversationExtensionItem) -> Void = { _ in },
        toggleExtensionRail: @escaping () -> Void = {},
        revealTranscript: @escaping () -> Void = {}
    ) {
        self.submit = submit
        self.composerTextChanged = composerTextChanged
        self.retryLoad = retryLoad
        self.attachFiles = attachFiles
        self.insertMemory = insertMemory
        self.removeAttachment = removeAttachment
        self.selectMentionSuggestion = selectMentionSuggestion
        self.selectSkillSuggestion = selectSkillSuggestion
        self.setModel = setModel
        self.setCustomModel = setCustomModel
        self.setReasoningEffort = setReasoningEffort
        self.setWebSearchMode = setWebSearchMode
        self.setMemoryMode = setMemoryMode
        self.setSafetySettings = setSafetySettings
        self.declineApproval = declineApproval
        self.approveOnce = approveOnce
        self.approveForSession = approveForSession
        self.dismissGuardrail = dismissGuardrail
        self.openGuardrailSettings = openGuardrailSettings
        self.openReviewChanges = openReviewChanges
        self.acceptReviewChanges = acceptReviewChanges
        self.revertReviewChanges = revertReviewChanges
        self.closeReviewChanges = closeReviewChanges
        self.acceptModReview = acceptModReview
        self.revertModReview = revertModReview
        self.openSkillsAndExtensions = openSkillsAndExtensions
        self.selectExtensionItem = selectExtensionItem
        self.toggleExtensionRail = toggleExtensionRail
        self.revealTranscript = revealTranscript
    }
}
