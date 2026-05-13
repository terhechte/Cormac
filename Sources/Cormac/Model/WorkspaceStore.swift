import Foundation

@MainActor
final class WorkspaceStore {
    typealias ChangeToken = UUID
    typealias ChangeHandler = (WorkspaceStore) -> Void

    private(set) var workspaces: [Workspace]
    private(set) var activeWorkspaceID: Workspace.ID?
    private var observers: [ChangeToken: ChangeHandler] = [:]

    init(workspaces: [Workspace] = [], activeWorkspaceID: Workspace.ID? = nil) {
        self.workspaces = workspaces
        self.activeWorkspaceID = activeWorkspaceID ?? workspaces.first?.id
    }

    func addObserver(_ handler: @escaping ChangeHandler) -> ChangeToken {
        let token = ChangeToken()
        observers[token] = handler
        return token
    }

    func removeObserver(_ token: ChangeToken) {
        observers.removeValue(forKey: token)
    }

    var activeWorkspace: Workspace? {
        guard let activeWorkspaceID else { return workspaces.first }
        return workspaces.first(where: { $0.id == activeWorkspaceID }) ?? workspaces.first
    }

    func workspace(with id: Workspace.ID) -> Workspace? {
        workspaces.first(where: { $0.id == id })
    }

    @discardableResult
    func addWorkspace(_ workspace: Workspace, activate: Bool = true) -> Workspace {
        workspaces.append(workspace)
        if activate {
            activeWorkspaceID = workspace.id
        }
        notify()
        return workspace
    }

    func removeWorkspace(_ id: Workspace.ID) {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        workspaces.remove(at: index)
        if activeWorkspaceID == id {
            activeWorkspaceID = workspaces.first?.id
        }
        notify()
    }

    func setActiveWorkspace(_ id: Workspace.ID) {
        guard workspaces.contains(where: { $0.id == id }) else { return }
        guard activeWorkspaceID != id else { return }
        activeWorkspaceID = id
        notify()
    }

    func moveWorkspace(_ id: Workspace.ID, to targetIndex: Int) {
        guard let fromIndex = workspaces.firstIndex(where: { $0.id == id }) else { return }
        let clampedTarget = max(0, min(workspaces.count - 1, targetIndex))
        guard fromIndex != clampedTarget else { return }
        let workspace = workspaces.remove(at: fromIndex)
        workspaces.insert(workspace, at: clampedTarget)
        notify()
    }

    @discardableResult
    func update(_ id: Workspace.ID, _ transform: (inout Workspace) -> Void) -> Bool {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return false }
        let before = workspaces[index]
        transform(&workspaces[index])
        guard workspaces[index] != before else { return false }
        notify()
        return true
    }

    /// Replace the full workspace list + active id in a single notification.
    /// Used by the File → Reset State action so observers (including the
    /// persistence save) don't fire once per removed workspace.
    func replaceAll(workspaces: [Workspace], activeWorkspaceID: Workspace.ID? = nil) {
        let resolvedActiveWorkspaceID = activeWorkspaceID ?? workspaces.first?.id
        guard self.workspaces != workspaces || self.activeWorkspaceID != resolvedActiveWorkspaceID else { return }
        self.workspaces = workspaces
        self.activeWorkspaceID = resolvedActiveWorkspaceID
        notify()
    }

    private func notify() {
        for handler in observers.values {
            handler(self)
        }
    }
}
