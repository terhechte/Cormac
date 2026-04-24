import Foundation

@MainActor
public final class LocalAIModelSettings {
    public static let shared = LocalAIModelSettings()

    public nonisolated static let didChange = Notification.Name("Cormac.LocalAIModelSettings.didChange")
    public nonisolated static let changedKeyInfoKey = "changedKey"

    public enum Key: String {
        case selectedModelID = "Cormac.ai.selectedModelID"
        case modelStorageDirectory = "Cormac.ai.modelStorageDirectory"
        case externalModelDirectory = "Cormac.ai.externalModelDirectory"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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

    public func resetModelStorageDirectory() {
        defaults.removeObject(forKey: Key.modelStorageDirectory.rawValue)
        post(.modelStorageDirectory)
    }

    public func clearExternalModelDirectory() {
        defaults.removeObject(forKey: Key.externalModelDirectory.rawValue)
        post(.externalModelDirectory)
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

