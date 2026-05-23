import ACPRegistry
import AppKit
import CormacACP
import CormacAI
import CormacDesignSystem
import SwiftUI

@MainActor
final class OnboardingWizardController: NSObject, NSWindowDelegate {
    private let registry = RegistryClient()
    private let installer = AgentInstaller()
    private weak var parentWindow: NSWindow?
    private var sheetWindow: NSWindow?

    func present(attachedTo parentWindow: NSWindow?) {
        guard let parentWindow,
              sheetWindow == nil,
              !AppPreferences.shared.onboardingCompleted else {
            return
        }

        let draft = OnboardingDraft(
            appleAvailability: AppleFoundationModelAvailability.current(),
            aiSettings: LocalAIModelSettings.shared
        )
        let rootView = OnboardingWizardView(
            initialDraft: draft,
            installGlobalCLI: { [weak self] in
                await self?.installGlobalCLI() ?? .failure("Onboarding is no longer available.")
            },
            installACPAgent: { [weak self] choice in
                await self?.installACPAgent(choice) ?? .failure("Onboarding is no longer available.")
            },
            finish: { [weak self] draft in
                await self?.finish(draft) ?? .failure("Onboarding is no longer available.")
            },
            skip: { [weak self] in
                self?.skip()
            }
        )

        let contentSize = NSSize(width: 920, height: 680)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: contentSize)

        let sheet = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        sheet.title = "Welcome to Cormac"
        sheet.titleVisibility = .hidden
        sheet.titlebarAppearsTransparent = true
        sheet.isReleasedWhenClosed = false
        sheet.contentMinSize = NSSize(width: 820, height: 620)
        sheet.contentView = hostingView
        sheet.delegate = self

        self.parentWindow = parentWindow
        sheetWindow = sheet
        parentWindow.beginSheet(sheet)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender == sheetWindow {
            parentWindow?.endSheet(sender)
            sheetWindow = nil
            parentWindow = nil
        }
        return true
    }

    private func finish(_ draft: OnboardingDraft) async -> OnboardingActionResult {
        apply(draft)
        AppPreferences.shared.onboardingCompleted = true
        dismissSheet()
        return .success("Onboarding complete.")
    }

    private func skip() {
        AppPreferences.shared.onboardingCompleted = true
        dismissSheet()
    }

    private func apply(_ draft: OnboardingDraft) {
        let preferences = AppPreferences.shared
        let aiSettings = LocalAIModelSettings.shared

        switch draft.composerChoice {
        case .appleFoundation:
            aiSettings.provider = .appleFoundation
        case .local:
            aiSettings.provider = .local
            aiSettings.selectedModelID = draft.selectedLocalModelID
        case .openAICompatible:
            aiSettings.provider = .openAICompatible
        case .agent:
            aiSettings.provider = .agent
            aiSettings.selectedAgentClient = draft.selectedAgentClient
        }

        preferences.cliAgentNotificationHooksEnabled = draft.installNotificationHooks
        preferences.cliAgentNotificationHooksAutoInstall = draft.installNotificationHooks
        preferences.agentBrowserSkillAutoInstall = draft.enableRemoteCLI
        preferences.vimBindingsEnabled = draft.vimBindingsEnabled

        if draft.enableRemoteCLI {
            CormacControlBridge.shared.prepareIfNeeded()
        }
        if draft.enableRemoteCLI, draft.installGlobalCLI {
            preferences.globalCLIInstallDirectory = AppPreferences.defaultGlobalCLIInstallDirectory()
            preferences.globalCLIInstallDate = Date()
        }
    }

    private func installGlobalCLI() async -> OnboardingActionResult {
        do {
            let installer = CormacGlobalCLIInstaller()
            let installed = try installer.install()
            return .success("Installed \(installed.joined(separator: ", ")) in \(installer.installDirectory.path).")
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func installACPAgent(_ choice: OnboardingDraft.ACPAgentChoice) async -> OnboardingActionResult {
        guard let registryID = choice.registryID else {
            return .success("No ACP agent selected.")
        }

        let store = ACPClientStore.shared
        if let existing = store.client(registryID: registryID) {
            store.selectClient(id: existing.id)
            return .success("\(existing.name) is already installed.")
        }

        do {
            guard let agent = try await registry.agent(id: registryID) else {
                return .failure("The ACP registry did not include \(choice.displayName).")
            }
            let installed = try await installer.install(agent)
            let client = ACPClientConfiguration(
                name: installed.name,
                executablePath: installed.executablePath,
                arguments: installed.arguments,
                environment: installed.environment,
                registryID: installed.id
            )
            store.upsertRegistryClient(client)
            return .success("Installed \(installed.name).")
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    private func dismissSheet() {
        guard let sheetWindow else { return }
        parentWindow?.endSheet(sheetWindow)
        self.sheetWindow = nil
        parentWindow = nil
    }
}

struct OnboardingActionResult: Equatable, Sendable {
    var isSuccess: Bool
    var message: String

    static func success(_ message: String) -> OnboardingActionResult {
        OnboardingActionResult(isSuccess: true, message: message)
    }

    static func failure(_ message: String) -> OnboardingActionResult {
        OnboardingActionResult(isSuccess: false, message: message)
    }
}

struct OnboardingDraft: Equatable {
    enum ComposerChoice: String, CaseIterable, Identifiable {
        case appleFoundation
        case local
        case openAICompatible
        case agent

        var id: String { rawValue }

        var title: String {
            switch self {
            case .appleFoundation: return "Apple Intelligence"
            case .local: return "Local SwiftLM"
            case .openAICompatible: return "OpenAI-compatible API"
            case .agent: return "Command-line agent"
            }
        }

        var symbolName: String {
            switch self {
            case .appleFoundation: return "sparkles"
            case .local: return "cpu"
            case .openAICompatible: return "network"
            case .agent: return "terminal"
            }
        }
    }

    enum ACPAgentChoice: String, CaseIterable, Identifiable {
        case none
        case claude
        case codex

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .none: return "None"
            case .claude: return "Claude"
            case .codex: return "Codex"
            }
        }

        var registryID: String? {
            switch self {
            case .none: return nil
            case .claude: return "claude-acp"
            case .codex: return "codex-acp"
            }
        }

        var detail: String {
            switch self {
            case .none:
                return "Skip for now. More ACP agents can be added later in Settings > Coding Agents."
            case .claude:
                return "Install Claude's ACP adapter for native coding-agent cards."
            case .codex:
                return "Install Codex ACP for native coding-agent cards."
            }
        }
    }

    var composerChoice: ComposerChoice
    var selectedLocalModelID: String?
    var selectedAgentClient: CommandLineAgentClient?
    var installNotificationHooks: Bool
    var enableRemoteCLI: Bool
    var installGlobalCLI: Bool
    var acpAgentChoice: ACPAgentChoice
    var vimBindingsEnabled: Bool
    var appleAvailability: AppleFoundationModelAvailability

    @MainActor
    init(
        appleAvailability: AppleFoundationModelAvailability,
        aiSettings: LocalAIModelSettings,
        installedAgents: [CommandLineAgentConfiguration] = CommandLineAgentResolver().resolvedConfigurations()
    ) {
        self.appleAvailability = appleAvailability
        selectedLocalModelID = aiSettings.selectedModelID ?? LocalAIModel.supported.first?.id
        selectedAgentClient = aiSettings.selectedAgentClient ?? installedAgents.first?.client
        installNotificationHooks = true
        enableRemoteCLI = true
        installGlobalCLI = true
        acpAgentChoice = .none
        vimBindingsEnabled = AppPreferences.shared.vimBindingsEnabled

        if appleAvailability.isAvailable {
            composerChoice = .appleFoundation
        } else if aiSettings.openAICompatibleConfiguration != nil {
            composerChoice = .openAICompatible
        } else if !installedAgents.isEmpty {
            composerChoice = .agent
        } else {
            composerChoice = .local
        }
    }
}

private enum OnboardingStep: Int, CaseIterable, Identifiable {
    case composer
    case notifications
    case remoteCLI
    case acpAgent
    case vim
    case tour

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .composer: return "Composer"
        case .notifications: return "Alerts"
        case .remoteCLI: return "Remote CLI"
        case .acpAgent: return "ACP Agent"
        case .vim: return "Vim"
        case .tour: return "Tour"
        }
    }

    var subtitle: String {
        switch self {
        case .composer: return "Choose command suggestions"
        case .notifications: return "Route agent prompts"
        case .remoteCLI: return "Expose cormac and cedit"
        case .acpAgent: return "Install one native agent"
        case .vim: return "Keyboard navigation"
        case .tour: return "Learn the window"
        }
    }

    var symbolName: String {
        switch self {
        case .composer: return "sparkles"
        case .notifications: return "bell.badge"
        case .remoteCLI: return "terminal"
        case .acpAgent: return "person.crop.square.stack"
        case .vim: return "keyboard"
        case .tour: return "rectangle.3.group"
        }
    }
}

@MainActor
private struct OnboardingWizardView: View {
    @State private var draft: OnboardingDraft
    @State private var step: OnboardingStep = .composer
    @State private var installedComposerAgents: [CommandLineAgentConfiguration]
    @State private var remoteCLIError: String?
    @State private var remoteCLIMessage: String?
    @State private var remoteCLIInstallCompleted = false
    @State private var acpError: String?
    @State private var acpMessage: String?
    @State private var acpInstalledChoice: OnboardingDraft.ACPAgentChoice?
    @State private var isWorking = false
    @State private var workingMessage = ""

    let installGlobalCLI: () async -> OnboardingActionResult
    let installACPAgent: (OnboardingDraft.ACPAgentChoice) async -> OnboardingActionResult
    let finish: (OnboardingDraft) async -> OnboardingActionResult
    let skip: () -> Void

    init(
        initialDraft: OnboardingDraft,
        installGlobalCLI: @escaping () async -> OnboardingActionResult,
        installACPAgent: @escaping (OnboardingDraft.ACPAgentChoice) async -> OnboardingActionResult,
        finish: @escaping (OnboardingDraft) async -> OnboardingActionResult,
        skip: @escaping () -> Void
    ) {
        _draft = State(initialValue: initialDraft)
        _installedComposerAgents = State(initialValue: CommandLineAgentResolver().resolvedConfigurations())
        self.installGlobalCLI = installGlobalCLI
        self.installACPAgent = installACPAgent
        self.finish = finish
        self.skip = skip
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                stepContent
                Divider()
                footer
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 820, minHeight: 620)
        .background(Color(nsColor: CormacDesign.Color.appBackground))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                Text("Welcome to Cormac")
                    .font(.system(size: 21, weight: .semibold))
                Text("Set up the parts that make terminal agents feel native.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, 4)

            VStack(spacing: 6) {
                ForEach(OnboardingStep.allCases) { candidate in
                    stepRow(candidate)
                }
            }

            Spacer()

            Text("Everything here can be changed later in Settings.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(width: 250)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.32))
    }

    private func stepRow(_ candidate: OnboardingStep) -> some View {
        let isCurrent = candidate == step
        let isPast = candidate.rawValue < step.rawValue
        return HStack(spacing: 10) {
            Image(systemName: isPast ? "checkmark.circle.fill" : candidate.symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isCurrent ? Color.accentColor : (isPast ? Color.green : Color.secondary))
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isCurrent ? Color.primary : Color.secondary)
                Text(candidate.subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isCurrent ? Color.accentColor.opacity(0.12) : Color.clear)
        )
    }

    @ViewBuilder
    private var stepContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch step {
            case .composer:
                composerStep
            case .notifications:
                notificationsStep
            case .remoteCLI:
                remoteCLIStep
            case .acpAgent:
                acpStep
            case .vim:
                vimStep
            case .tour:
                tourStep
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var composerStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(
                "Choose a composer model",
                "The command composer turns plain-language requests into shell commands."
            )

            VStack(spacing: 10) {
                composerOption(.appleFoundation, detail: draft.appleAvailability.displayReason)
                    .disabled(!draft.appleAvailability.isAvailable)
                composerOption(.local, detail: "Runs a selected SwiftLM model locally. Download or manage models in Settings > AI.")
                composerOption(.openAICompatible, detail: LocalAIModelSettings.shared.openAICompatibleConfiguration == nil
                               ? "Configure host, API key, and model in Settings > AI before using this provider."
                               : "Use the configured OpenAI-compatible provider from Settings > AI.")
                    .disabled(LocalAIModelSettings.shared.openAICompatibleConfiguration == nil)
                composerOption(.agent, detail: installedComposerAgents.isEmpty
                               ? "Install Codex, Claude, or another supported CLI on PATH before using agent composition."
                               : "Use an installed CLI agent for one-shot command suggestions.")
                    .disabled(installedComposerAgents.isEmpty)
            }

            if draft.composerChoice == .local {
                Picker("Local model", selection: Binding(
                    get: { draft.selectedLocalModelID ?? LocalAIModel.supported.first?.id ?? "" },
                    set: { draft.selectedLocalModelID = $0 }
                )) {
                    ForEach(LocalAIModel.supported) { model in
                        Text(model.displayName).tag(model.id)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 280)
            }

            if draft.composerChoice == .agent, !installedComposerAgents.isEmpty {
                Picker("Agent", selection: Binding(
                    get: { draft.selectedAgentClient ?? installedComposerAgents.first?.client },
                    set: { draft.selectedAgentClient = $0 }
                )) {
                    ForEach(installedComposerAgents, id: \.client) { configuration in
                        Text(configuration.client.displayName).tag(Optional(configuration.client))
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 280)
            }
        }
    }

    private func composerOption(_ choice: OnboardingDraft.ComposerChoice, detail: String) -> some View {
        optionButton(
            isSelected: draft.composerChoice == choice,
            symbolName: choice.symbolName,
            title: choice.title,
            detail: detail
        ) {
            draft.composerChoice = choice
        }
    }

    private var notificationsStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(
                "Install agent alert hooks",
                "Cormac can surface Claude and Codex permission prompts, questions, idle states, and replies as native attention events."
            )

            Toggle(isOn: $draft.installNotificationHooks) {
                Label("Install CLI notification hooks", systemImage: "bell.badge")
                    .font(.system(size: 14, weight: .semibold))
            }
            .toggleStyle(.switch)

            infoBox(
                symbolName: "externaldrive.badge.checkmark",
                title: "What changes",
                message: "When enabled, Cormac writes hook entries into ~/.claude/settings.json and ~/.codex/hooks.json. New agent sessions pick them up at startup."
            )

            infoBox(
                symbolName: "slider.horizontal.3",
                title: "Reversible",
                message: "The same controls live in Settings > Agent Alerts, including the delivery choice between macOS banners and Cormac floating notifications."
            )
        }
    }

    private var remoteCLIStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(
                "Install the Cormac remote CLI",
                "Expose cormac and cedit to Cormac-launched agents and optionally to your normal shell."
            )

            Toggle(isOn: $draft.enableRemoteCLI) {
                Label("Enable Cormac remote tools for agents", systemImage: "terminal")
                    .font(.system(size: 14, weight: .semibold))
            }
            .toggleStyle(.switch)
            .onChange(of: draft.enableRemoteCLI) { _, enabled in
                if !enabled {
                    draft.installGlobalCLI = false
                } else {
                    draft.installGlobalCLI = true
                }
                remoteCLIError = nil
                remoteCLIMessage = nil
                remoteCLIInstallCompleted = false
            }

            Toggle(isOn: $draft.installGlobalCLI) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Also install cormac and cedit in \(AppPreferences.defaultGlobalCLIInstallDirectory().path)")
                        .font(.system(size: 13, weight: .medium))
                    Text("Existing unrelated files at those paths will not be overwritten.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .disabled(!draft.enableRemoteCLI)
            .onChange(of: draft.installGlobalCLI) { _, _ in
                remoteCLIError = nil
                remoteCLIMessage = nil
                remoteCLIInstallCompleted = false
            }

            infoBox(
                symbolName: "wand.and.stars",
                title: "Agent discovery",
                message: "Cormac writes discovery skills only under existing agent config directories so terminal agents can learn the cormac and cedit commands."
            )

            if let remoteCLIMessage {
                statusBox(symbolName: "checkmark.circle.fill", message: remoteCLIMessage, color: .green)
            }
            if let remoteCLIError {
                statusBox(symbolName: "exclamationmark.triangle.fill", message: remoteCLIError, color: .orange)
            }
        }
    }

    private var acpStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(
                "Install one optional ACP agent",
                "ACP agents run as native coding-agent cards. More agents can be added later in Settings > Coding Agents."
            )

            VStack(spacing: 10) {
                ForEach(OnboardingDraft.ACPAgentChoice.allCases) { choice in
                    optionButton(
                        isSelected: draft.acpAgentChoice == choice,
                        symbolName: acpSymbol(for: choice),
                        title: choice.displayName,
                        detail: choice.detail
                    ) {
                        draft.acpAgentChoice = choice
                        acpError = nil
                        acpMessage = nil
                    }
                }
            }

            if let acpMessage {
                statusBox(symbolName: "checkmark.circle.fill", message: acpMessage, color: .green)
            }
            if let acpError {
                statusBox(symbolName: "exclamationmark.triangle.fill", message: acpError, color: .orange)
            }
        }
    }

    private var vimStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(
                "Choose keyboard navigation",
                "Vim bindings add Normal-mode navigation to non-terminal cards. Terminal cards are never intercepted."
            )

            Toggle(isOn: $draft.vimBindingsEnabled) {
                Label("Enable Vim bindings for non-terminal cards", systemImage: "keyboard")
                    .font(.system(size: 14, weight: .semibold))
            }
            .toggleStyle(.switch)

            infoBox(
                symbolName: "control",
                title: "Mode toggle",
                message: "Use Ctrl+; to move between Insert and Normal mode. Card-specific shortcuts can be reviewed from the shortcut overview."
            )

            infoBox(
                symbolName: "rectangle.on.rectangle",
                title: "Scope",
                message: "Browser, file-list, image/PDF, git-diff, editor, and coding-agent cards can use Vim navigation. Terminal input remains raw."
            )
        }
    }

    private var tourStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepHeader(
                "The Cormac window at a glance",
                "The workspace is built around cards, sidebars, a toolbar, and the quick terminal."
            )
            WindowWireframeView()
                .frame(maxWidth: .infinity)
                .frame(height: 390)
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Button("Skip Setup") {
                skip()
            }
            .disabled(isWorking)

            Spacer()

            if step == .remoteCLI, remoteCLIError != nil {
                Button("Continue Without Global CLI") {
                    draft.installGlobalCLI = false
                    remoteCLIError = nil
                    remoteCLIInstallCompleted = true
                    moveToNextStep()
                }
                .disabled(isWorking)

                Button("Retry") {
                    Task { await handleRemoteCLIAdvance() }
                }
                .disabled(isWorking)
            }

            if step == .acpAgent, acpError != nil {
                Button("Continue Without ACP") {
                    draft.acpAgentChoice = .none
                    acpError = nil
                    acpInstalledChoice = OnboardingDraft.ACPAgentChoice.none
                    moveToNextStep()
                }
                .disabled(isWorking)

                Button("Retry") {
                    Task { await handleACPAdvance() }
                }
                .disabled(isWorking)
            }

            Button("Back") {
                moveToPreviousStep()
            }
            .disabled(step == .composer || isWorking)

            Button(primaryButtonTitle) {
                Task { await primaryAction() }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!canAdvance || isWorking)
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .overlay(alignment: .center) {
            if isWorking {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(workingMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var primaryButtonTitle: String {
        step == .tour ? "Finish" : "Next"
    }

    private var canAdvance: Bool {
        switch step {
        case .composer:
            return composerSelectionIsValid
        default:
            return true
        }
    }

    private var composerSelectionIsValid: Bool {
        switch draft.composerChoice {
        case .appleFoundation:
            return draft.appleAvailability.isAvailable
        case .local:
            return draft.selectedLocalModelID != nil
        case .openAICompatible:
            return LocalAIModelSettings.shared.openAICompatibleConfiguration != nil
        case .agent:
            return draft.selectedAgentClient != nil
        }
    }

    private func primaryAction() async {
        switch step {
        case .remoteCLI:
            await handleRemoteCLIAdvance()
        case .acpAgent:
            await handleACPAdvance()
        case .tour:
            isWorking = true
            workingMessage = "Finishing setup..."
            _ = await finish(draft)
            isWorking = false
        default:
            moveToNextStep()
        }
    }

    private func handleRemoteCLIAdvance() async {
        guard draft.enableRemoteCLI, draft.installGlobalCLI, !remoteCLIInstallCompleted else {
            moveToNextStep()
            return
        }

        remoteCLIError = nil
        remoteCLIMessage = nil
        isWorking = true
        workingMessage = "Installing cormac and cedit..."
        let result = await installGlobalCLI()
        isWorking = false
        if result.isSuccess {
            remoteCLIInstallCompleted = true
            remoteCLIMessage = result.message
            moveToNextStep()
        } else {
            remoteCLIError = result.message
        }
    }

    private func handleACPAdvance() async {
        guard draft.acpAgentChoice != .none,
              acpInstalledChoice != draft.acpAgentChoice else {
            moveToNextStep()
            return
        }

        acpError = nil
        acpMessage = nil
        isWorking = true
        workingMessage = "Installing \(draft.acpAgentChoice.displayName)..."
        let result = await installACPAgent(draft.acpAgentChoice)
        isWorking = false
        if result.isSuccess {
            acpInstalledChoice = draft.acpAgentChoice
            acpMessage = result.message
            moveToNextStep()
        } else {
            acpError = result.message
        }
    }

    private func moveToNextStep() {
        guard let next = OnboardingStep(rawValue: step.rawValue + 1) else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            step = next
        }
    }

    private func moveToPreviousStep() {
        guard let previous = OnboardingStep(rawValue: step.rawValue - 1) else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            step = previous
        }
    }

    private func stepHeader(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 24, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func optionButton(
        isSelected: Bool,
        symbolName: String,
        title: String,
        detail: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbolName)
                    .font(.system(size: 17, weight: .semibold))
                    .frame(width: 28, height: 28)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.65))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.10) : Color(nsColor: .controlBackgroundColor).opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor.opacity(0.55) : Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func infoBox(symbolName: String, title: String, message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbolName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        )
    }

    private func statusBox(symbolName: String, message: String, color: Color) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbolName)
                .foregroundStyle(color)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(color.opacity(0.12))
        )
    }

    private func acpSymbol(for choice: OnboardingDraft.ACPAgentChoice) -> String {
        switch choice {
        case .none: return "slash.circle"
        case .claude: return "text.bubble"
        case .codex: return "curlybraces.square"
        }
    }
}

@MainActor
private struct WindowWireframeView: View {
    private struct Callout: Identifiable {
        let id: String
        let title: String
        let detail: String
        let labelAnchor: UnitPoint
        let targetAnchor: UnitPoint
        let alignment: HorizontalAlignment
    }

    private let callouts: [Callout] = [
        Callout(
            id: "toolbar",
            title: "Window toolbar",
            detail: "Workspace tabs, sidebars, new-card, and shortcuts live here.",
            labelAnchor: UnitPoint(x: 0.13, y: 0.02),
            targetAnchor: UnitPoint(x: 0.50, y: 0.16),
            alignment: .leading
        ),
        Callout(
            id: "left",
            title: "Left sidebar",
            detail: "Files, sessions, and workspace context.",
            labelAnchor: UnitPoint(x: 0.02, y: 0.38),
            targetAnchor: UnitPoint(x: 0.22, y: 0.47),
            alignment: .leading
        ),
        Callout(
            id: "right",
            title: "Right sidebar",
            detail: "Work notes and focused context when enabled.",
            labelAnchor: UnitPoint(x: 0.77, y: 0.38),
            targetAnchor: UnitPoint(x: 0.78, y: 0.48),
            alignment: .leading
        ),
        Callout(
            id: "cards",
            title: "Cards",
            detail: "Terminals, editors, browsers, diffs, and agents sit side by side.",
            labelAnchor: UnitPoint(x: 0.74, y: 0.78),
            targetAnchor: UnitPoint(x: 0.51, y: 0.49),
            alignment: .leading
        ),
        Callout(
            id: "quick",
            title: "Quick terminal",
            detail: "A bottom terminal opens without changing your card layout.",
            labelAnchor: UnitPoint(x: 0.04, y: 0.83),
            targetAnchor: UnitPoint(x: 0.50, y: 0.79),
            alignment: .leading
        ),
    ]

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let windowRect = CGRect(
                x: size.width * 0.22,
                y: size.height * 0.16,
                width: size.width * 0.56,
                height: size.height * 0.68
            )

            ZStack {
                wireframe(in: windowRect)
                Canvas { context, canvasSize in
                    for callout in callouts {
                        let start = point(for: callout.labelAnchor, in: canvasSize)
                        let end = point(for: callout.targetAnchor, in: canvasSize)
                        var path = Path()
                        path.move(to: start)
                        let controlA = CGPoint(x: (start.x + end.x) / 2, y: start.y)
                        let controlB = CGPoint(x: (start.x + end.x) / 2, y: end.y)
                        path.addCurve(to: end, control1: controlA, control2: controlB)
                        context.stroke(path, with: .color(.secondary.opacity(0.45)), lineWidth: 1)
                        context.fill(
                            Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)),
                            with: .color(.accentColor)
                        )
                    }
                }

                ForEach(callouts) { callout in
                    calloutLabel(callout)
                        .frame(width: 150, alignment: callout.alignment == .leading ? .leading : .trailing)
                        .position(
                            x: size.width * callout.labelAnchor.x,
                            y: size.height * callout.labelAnchor.y
                        )
                }
            }
        }
        .padding(.vertical, 8)
    }

    private func point(for anchor: UnitPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: size.width * anchor.x, y: size.height * anchor.y)
    }

    private func wireframe(in rect: CGRect) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .windowBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                .shadow(color: .black.opacity(0.16), radius: 12, y: 6)

            Rectangle()
                .fill(Color(nsColor: .controlBackgroundColor))
                .frame(height: rect.height * 0.15)
                .overlay(alignment: .leading) {
                    HStack(spacing: 8) {
                        ForEach(["sidebar.left", "rectangle.portrait.badge.plus", "questionmark.circle", "sidebar.right"], id: \.self) { symbol in
                            Image(systemName: symbol)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 20, height: 20)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .controlColor).opacity(0.55)))
                        }
                    }
                    .padding(.leading, 14)
                }

            Rectangle()
                .fill(Color(cormacHex: "#23303A"))
                .frame(width: rect.width * 0.22, height: rect.height * 0.72)
                .offset(y: rect.height * 0.15)

            Rectangle()
                .fill(Color(cormacHex: "#30312B"))
                .frame(width: rect.width * 0.20, height: rect.height * 0.72)
                .offset(x: rect.width * 0.80, y: rect.height * 0.15)

            HStack(spacing: 10) {
                cardTile(title: "Terminal", color: Color(cormacHex: "#1D252C"))
                cardTile(title: "Editor", color: Color(cormacHex: "#23262F"))
            }
            .frame(width: rect.width * 0.54, height: rect.height * 0.46)
            .offset(x: rect.width * 0.24, y: rect.height * 0.22)

            RoundedRectangle(cornerRadius: 6)
                .fill(Color(cormacHex: "#141B20"))
                .overlay(alignment: .leading) {
                    Text("$ git status")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color(cormacHex: "#D0E8D2"))
                        .padding(.leading, 12)
                }
                .frame(width: rect.width * 0.54, height: rect.height * 0.14)
                .offset(x: rect.width * 0.24, y: rect.height * 0.70)

            Rectangle()
                .fill(Color(nsColor: .separatorColor).opacity(0.45))
                .frame(height: rect.height * 0.06)
                .offset(y: rect.height * 0.94)
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
    }

    private func cardTile(title: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
                .frame(height: 24)
                .overlay(alignment: .leading) {
                    Text(title)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 8)
                }
            color
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(0..<5, id: \.self) { index in
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color.white.opacity(index == 0 ? 0.34 : 0.18))
                                .frame(width: index == 2 ? 70 : 92, height: 4)
                        }
                    }
                    .padding(10)
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor).opacity(0.65), lineWidth: 1))
    }

    private func calloutLabel(_ callout: Callout) -> some View {
        VStack(alignment: callout.alignment, spacing: 4) {
            Text(callout.title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary)
            Text(callout.detail)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct CormacGlobalCLIInstaller {
    enum InstallError: LocalizedError {
        case helperUnavailable
        case missingWrapper(String)
        case existingUnrelatedFile(URL)

        var errorDescription: String? {
            switch self {
            case .helperUnavailable:
                return "CormacAgentHook is not available in this app bundle. Build or launch the bundled app before installing global CLI commands."
            case .missingWrapper(let name):
                return "The \(name) wrapper could not be prepared."
            case .existingUnrelatedFile(let url):
                return "\(url.path) already exists and was not created by Cormac. Remove it or choose Continue Without Global CLI."
            }
        }
    }

    let installDirectory: URL

    init(installDirectory: URL = AppPreferences.defaultGlobalCLIInstallDirectory()) {
        self.installDirectory = installDirectory
    }

    func install() throws -> [String] {
        guard CormacControlBridge.shared.helperURL != nil else {
            throw InstallError.helperUnavailable
        }

        CormacControlBridge.shared.prepareIfNeeded()
        try FileManager.default.createDirectory(at: installDirectory, withIntermediateDirectories: true)

        var installed: [String] = []
        for command in ["cormac", "cedit"] {
            let source = CormacControlBridge.shared.wrapperDirectoryURL.appendingPathComponent(command)
            guard FileManager.default.fileExists(atPath: source.path) else {
                throw InstallError.missingWrapper(command)
            }
            let destination = installDirectory.appendingPathComponent(command)
            try installSymlink(from: destination, to: source)
            installed.append(command)
        }
        return installed
    }

    private func installSymlink(from destination: URL, to source: URL) throws {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: destination.path) || isSymlink(destination) {
            guard try canReplaceExistingItem(destination, expectedTarget: source) else {
                throw InstallError.existingUnrelatedFile(destination)
            }
            try fileManager.removeItem(at: destination)
        }
        try fileManager.createSymbolicLink(at: destination, withDestinationURL: source)
    }

    private func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    private func canReplaceExistingItem(_ url: URL, expectedTarget: URL) throws -> Bool {
        if isSymlink(url) {
            let target = try FileManager.default.destinationOfSymbolicLink(atPath: url.path)
            if target == expectedTarget.path {
                return true
            }
            return target.contains("/Cormac/AgentTools/bin/")
        }

        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return false
        }
        return text.contains("# Cormac onboarding launcher")
    }
}
