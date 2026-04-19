import Foundation

@MainActor
final class RecentFolders {
    static let shared = RecentFolders()

    private let defaults: UserDefaults
    private let key = "Cormac.recentFolders"
    private let limit = 8

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var urls: [URL] {
        let paths = defaults.stringArray(forKey: key) ?? []
        return paths.compactMap { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    func record(_ url: URL) {
        let path = url.standardizedFileURL.path
        var paths = defaults.stringArray(forKey: key) ?? []
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        if paths.count > limit {
            paths = Array(paths.prefix(limit))
        }
        defaults.set(paths, forKey: key)
    }
}
