import Foundation

@MainActor
public final class LocalAIModelSettings {
    public static let shared = LocalAIModelSettings()

    public nonisolated static let didChange = Notification.Name("Cormac.LocalAIModelSettings.didChange")
    public nonisolated static let changedKeyInfoKey = "changedKey"

    public enum Key: String {
        case provider = "Cormac.ai.provider"
        case selectedModelID = "Cormac.ai.selectedModelID"
        case modelStorageDirectory = "Cormac.ai.modelStorageDirectory"
        case externalModelDirectory = "Cormac.ai.externalModelDirectory"
        case openAICompatiblePresetID = "Cormac.ai.openAICompatible.presetID"
        case openAICompatibleBaseURL = "Cormac.ai.openAICompatible.baseURL"
        case openAICompatibleAPIKey = "Cormac.ai.openAICompatible.apiKey"
        case openAICompatibleModel = "Cormac.ai.openAICompatible.model"
        case selectedAgentClient = "Cormac.ai.agent.selectedClient"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var provider: AIModelProvider {
        get {
            guard let rawValue = defaults.string(forKey: Key.provider.rawValue),
                  let provider = AIModelProvider(rawValue: rawValue) else {
                return .local
            }
            return provider
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.provider.rawValue)
            post(.provider)
        }
    }

    public var selectedModelID: String? {
        get {
            guard let id = defaults.string(forKey: Key.selectedModelID.rawValue),
                  LocalAIModel.model(id: id) != nil else {
                return nil
            }
            return id
        }
        set {
            if let newValue, LocalAIModel.model(id: newValue) != nil {
                defaults.set(newValue, forKey: Key.selectedModelID.rawValue)
            } else {
                defaults.removeObject(forKey: Key.selectedModelID.rawValue)
            }
            post(.selectedModelID)
        }
    }

    public var selectedModel: LocalAIModel? {
        get { LocalAIModel.model(id: selectedModelID) }
        set { selectedModelID = newValue?.id }
    }

    public var modelStorageDirectory: URL {
        get {
            guard let path = defaults.string(forKey: Key.modelStorageDirectory.rawValue), !path.isEmpty else {
                return Self.defaultModelStorageDirectory()
            }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set {
            defaults.set(newValue.path, forKey: Key.modelStorageDirectory.rawValue)
            post(.modelStorageDirectory)
        }
    }

    public var externalModelDirectory: URL? {
        get {
            guard let path = defaults.string(forKey: Key.externalModelDirectory.rawValue), !path.isEmpty else {
                return nil
            }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set {
            if let newValue {
                defaults.set(newValue.path, forKey: Key.externalModelDirectory.rawValue)
            } else {
                defaults.removeObject(forKey: Key.externalModelDirectory.rawValue)
            }
            post(.externalModelDirectory)
        }
    }

    public var openAICompatiblePresetID: String {
        get {
            let id = defaults.string(forKey: Key.openAICompatiblePresetID.rawValue)
            return OpenAICompatibleProviderPreset.preset(id: id)?.id
                ?? OpenAICompatibleProviderPreset.supported.first?.id
                ?? "custom"
        }
        set {
            let preset = OpenAICompatibleProviderPreset.preset(id: newValue)
                ?? OpenAICompatibleProviderPreset.supported.first { $0.id == "custom" }
            defaults.set(preset?.id ?? newValue, forKey: Key.openAICompatiblePresetID.rawValue)
            if let preset, preset.id != "custom" {
                defaults.set(preset.baseURL, forKey: Key.openAICompatibleBaseURL.rawValue)
                defaults.set(preset.defaultModel, forKey: Key.openAICompatibleModel.rawValue)
            }
            post(.openAICompatiblePresetID)
        }
    }

    public var openAICompatibleBaseURLString: String {
        get {
            let stored = defaults.string(forKey: Key.openAICompatibleBaseURL.rawValue) ?? ""
            if !stored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return stored
            }
            return OpenAICompatibleProviderPreset.preset(id: openAICompatiblePresetID)?.baseURL ?? ""
        }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.openAICompatibleBaseURL.rawValue)
            post(.openAICompatibleBaseURL)
        }
    }

    public var openAICompatibleAPIKey: String {
        get { defaults.string(forKey: Key.openAICompatibleAPIKey.rawValue) ?? "" }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.openAICompatibleAPIKey.rawValue)
            post(.openAICompatibleAPIKey)
        }
    }

    public var openAICompatibleModel: String {
        get {
            let stored = defaults.string(forKey: Key.openAICompatibleModel.rawValue) ?? ""
            if !stored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return stored
            }
            return OpenAICompatibleProviderPreset.preset(id: openAICompatiblePresetID)?.defaultModel ?? ""
        }
        set {
            defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Key.openAICompatibleModel.rawValue)
            post(.openAICompatibleModel)
        }
    }

    public var openAICompatibleConfiguration: OpenAICompatibleConfiguration? {
        let baseURLString = openAICompatibleBaseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = openAICompatibleAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = openAICompatibleModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseURLString.isEmpty,
              !apiKey.isEmpty,
              !model.isEmpty,
              let baseURL = URL(string: baseURLString) else {
            return nil
        }
        return OpenAICompatibleConfiguration(baseURL: baseURL, apiKey: apiKey, model: model)
    }

    public var selectedAgentClient: CommandLineAgentClient? {
        get {
            guard let rawValue = defaults.string(forKey: Key.selectedAgentClient.rawValue) else {
                return nil
            }
            return CommandLineAgentClient(rawValue: rawValue)
        }
        set {
            if let newValue {
                defaults.set(newValue.rawValue, forKey: Key.selectedAgentClient.rawValue)
            } else {
                defaults.removeObject(forKey: Key.selectedAgentClient.rawValue)
            }
            post(.selectedAgentClient)
        }
    }

    public func resetModelStorageDirectory() {
        defaults.removeObject(forKey: Key.modelStorageDirectory.rawValue)
        post(.modelStorageDirectory)
    }

    public func clearExternalModelDirectory() {
        defaults.removeObject(forKey: Key.externalModelDirectory.rawValue)
        post(.externalModelDirectory)
    }

    public func resolvedConfiguration() -> AIModelConfiguration? {
        switch provider {
        case .local:
            guard let model = selectedModel,
                  let location = LocalAIModelResolver().resolvedLocation(
                      for: model,
                      modelStorageDirectory: modelStorageDirectory,
                      externalModelDirectory: externalModelDirectory
                  ) else {
                return nil
            }
            return .local(location)
        case .appleFoundation:
            return .appleFoundation
        case .openAICompatible:
            guard let configuration = openAICompatibleConfiguration else { return nil }
            return .openAICompatible(configuration)
        case .agent:
            guard let configuration = CommandLineAgentResolver().resolvedConfiguration(
                preferredClient: selectedAgentClient
            ) else { return nil }
            return .agent(configuration)
        }
    }

    public static func defaultModelStorageDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("Cormac", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
    }

    private func post(_ key: Key) {
        NotificationCenter.default.post(
            name: Self.didChange,
            object: self,
            userInfo: [Self.changedKeyInfoKey: key.rawValue]
        )
    }
}
