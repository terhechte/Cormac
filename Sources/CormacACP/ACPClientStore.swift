import Foundation

@MainActor
public final class ACPClientStore {
    public static let shared = ACPClientStore()
    public static let didChange = Notification.Name("CormacACP.ACPClientStore.didChange")

    public private(set) var clients: [ACPClientConfiguration] = []
    public private(set) var lastSelectedClientID: ACPClientConfiguration.ID?
    public private(set) var defaultClientID: ACPClientConfiguration.ID?

    private let fileURL: URL
    private let defaults: UserDefaults
    private static let lastSelectedClientDefaultsKey = "CormacACP.ACPClientStore.lastSelectedClientID"
    private static let defaultClientDefaultsKey = "CormacACP.ACPClientStore.defaultClientID"

    public init(fileURL: URL = ACPClientStore.defaultFileURL(), defaults: UserDefaults = .standard) {
        self.fileURL = fileURL
        self.defaults = defaults
        load()
    }

    public static func defaultFileURL() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support
            .appendingPathComponent("Cormac", isDirectory: true)
            .appendingPathComponent("acp-clients.json")
    }

    public func client(id: UUID) -> ACPClientConfiguration? {
        clients.first { $0.id == id }
    }

    public func client(registryID: String) -> ACPClientConfiguration? {
        clients.first { $0.registryID == registryID }
    }

    public var preferredClient: ACPClientConfiguration? {
        if let defaultClientID,
           let client = client(id: defaultClientID) {
            return client
        }
        if let lastSelectedClientID,
           let client = client(id: lastSelectedClientID) {
            return client
        }
        return clients.last
    }

    public func selectClient(id: UUID) {
        guard client(id: id) != nil else { return }
        guard lastSelectedClientID != id else { return }
        lastSelectedClientID = id
        persistLastSelectedClientID()
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    /// Sets the explicit default client used for new ACP cards. Pass `nil` to
    /// fall back to the most-recently-used client.
    public func setDefaultClient(id: UUID?) {
        if let id, client(id: id) == nil { return }
        guard defaultClientID != id else { return }
        defaultClientID = id
        persistDefaultClientID()
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    public func upsert(_ client: ACPClientConfiguration) {
        if let index = clients.firstIndex(where: { $0.id == client.id }) {
            clients[index] = client
        } else {
            clients.append(client)
        }
        if lastSelectedClientID == nil {
            lastSelectedClientID = client.id
            persistLastSelectedClientID()
        }
        save()
    }

    public func upsertRegistryClient(_ client: ACPClientConfiguration) {
        guard let registryID = client.registryID else {
            upsert(client)
            return
        }

        if let index = clients.firstIndex(where: { $0.registryID == registryID }) {
            var updated = client
            updated.id = clients[index].id
            clients[index] = updated
            lastSelectedClientID = updated.id
        } else {
            clients.append(client)
            lastSelectedClientID = client.id
        }
        persistLastSelectedClientID()
        save()
    }

    public func remove(id: UUID) {
        clients.removeAll { $0.id == id }
        if lastSelectedClientID == id {
            lastSelectedClientID = clients.last?.id
            persistLastSelectedClientID()
        }
        if defaultClientID == id {
            defaultClientID = nil
            persistDefaultClientID()
        }
        save()
    }

    private func load() {
        if let rawID = defaults.string(forKey: Self.lastSelectedClientDefaultsKey) {
            lastSelectedClientID = UUID(uuidString: rawID)
        }
        if let rawID = defaults.string(forKey: Self.defaultClientDefaultsKey) {
            defaultClientID = UUID(uuidString: rawID)
        }
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ACPClientConfiguration].self, from: data) else {
            clients = []
            return
        }
        clients = decoded
        if let lastSelectedClientID,
           client(id: lastSelectedClientID) == nil {
            self.lastSelectedClientID = clients.last?.id
            persistLastSelectedClientID()
        }
        if let defaultClientID,
           client(id: defaultClientID) == nil {
            self.defaultClientID = nil
            persistDefaultClientID()
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(clients)
            try data.write(to: fileURL, options: .atomic)
            NotificationCenter.default.post(name: Self.didChange, object: self)
        } catch {
            NotificationCenter.default.post(name: Self.didChange, object: self)
        }
    }

    private func persistLastSelectedClientID() {
        if let lastSelectedClientID {
            defaults.set(lastSelectedClientID.uuidString, forKey: Self.lastSelectedClientDefaultsKey)
        } else {
            defaults.removeObject(forKey: Self.lastSelectedClientDefaultsKey)
        }
    }

    private func persistDefaultClientID() {
        if let defaultClientID {
            defaults.set(defaultClientID.uuidString, forKey: Self.defaultClientDefaultsKey)
        } else {
            defaults.removeObject(forKey: Self.defaultClientDefaultsKey)
        }
    }
}
