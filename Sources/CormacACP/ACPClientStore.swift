import Foundation

@MainActor
public final class ACPClientStore {
    public static let shared = ACPClientStore()
    public static let didChange = Notification.Name("CormacACP.ACPClientStore.didChange")

    public private(set) var clients: [ACPClientConfiguration] = []

    private let fileURL: URL

    public init(fileURL: URL = ACPClientStore.defaultFileURL()) {
        self.fileURL = fileURL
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

    public func upsert(_ client: ACPClientConfiguration) {
        if let index = clients.firstIndex(where: { $0.id == client.id }) {
            clients[index] = client
        } else {
            clients.append(client)
        }
        save()
    }

    public func remove(id: UUID) {
        clients.removeAll { $0.id == id }
        save()
    }

    private func load() {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([ACPClientConfiguration].self, from: data) else {
            clients = []
            return
        }
        clients = decoded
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
}
