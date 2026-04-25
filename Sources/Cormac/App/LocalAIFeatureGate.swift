import CormacAI
import Foundation

@MainActor
enum LocalAIFeatureGate {
    static func requireConfiguredModel(featureName: String) -> AIModelConfiguration? {
        let settings = LocalAIModelSettings.shared
        guard let configuration = settings.resolvedConfiguration() else {
            SettingsWindowController.shared.presentAISetup(
                message: "Configure an AI provider before using \(featureName)."
            )
            return nil
        }
        return configuration
    }
}
