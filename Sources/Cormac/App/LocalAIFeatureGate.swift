import CormacAI
import Foundation

@MainActor
enum LocalAIFeatureGate {
    static func requireConfiguredModel(featureName: String) -> AIModelConfiguration? {
        let settings = LocalAIModelSettings.shared
        guard let configuration = settings.resolvedConfiguration() else {
            let message = settings.provider == .agent
                ? "Install a supported command-line agent before using \(featureName) with the Agent provider."
                : "Configure an AI provider before using \(featureName)."
            SettingsWindowController.shared.presentAISetup(
                message: message
            )
            return nil
        }
        return configuration
    }
}
