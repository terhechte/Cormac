import AppKit
import Foundation

/// Singleton observed by `WorkspaceWindowController` to drive the "Indexing…"
/// footer indicator. The startup scan (see `CormacApp.applicationDidFinishLaunching`)
/// publishes per-provider progress messages here; the window controller
/// subscribes and shows/hides the indicator accordingly.
@MainActor
final class IndexingStatus {
    static let shared = IndexingStatus()

    private init() {}

    private(set) var isActive: Bool = false
    private(set) var message: String = ""

    private var observers: [(UUID, (Bool, String) -> Void)] = []

    /// Register `block` to be called whenever the state changes. The block
    /// is also invoked synchronously with the current state so the caller
    /// can paint its initial UI without a race. Returns a token the caller
    /// can pass to `removeObserver` on teardown.
    @discardableResult
    func addObserver(_ block: @escaping (Bool, String) -> Void) -> UUID {
        let id = UUID()
        observers.append((id, block))
        block(isActive, message)
        return id
    }

    func removeObserver(_ id: UUID) {
        observers.removeAll { $0.0 == id }
    }

    func begin(_ message: String) {
        isActive = true
        self.message = message
        notify()
    }

    func update(_ message: String) {
        guard isActive else { return }
        self.message = message
        notify()
    }

    func finish() {
        isActive = false
        message = ""
        notify()
    }

    private func notify() {
        for (_, block) in observers { block(isActive, message) }
    }
}
