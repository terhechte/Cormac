import CormacAI
import Foundation

@MainActor
enum LocalAIFeatureGate {
    static func requireConfiguredModel(featureName: String) -> LocalAIModelLocation? {
        let settings = LocalAIModelSettings.shared
        guard let model = settings.selectedModel,
              let location = LocalAIModelResolver().resolvedLocation(
                  for: model,
                  modelStorageDirectory: settings.modelStorageDirectory,
                  externalModelDirectory: settings.externalModelDirectory
              ) else {
            SettingsWindowController.shared.presentAISetup(
                message: "Download or choose a local model before using \(featureName)."
            )
            return nil
        }
        return location
    }
}

