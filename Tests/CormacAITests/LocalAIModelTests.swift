import CormacAI
import Foundation
import XCTest

final class LocalAIModelTests: XCTestCase {
    func testSupportedModelCatalogMatchesSettingsOptions() {
        XCTAssertEqual(
            LocalAIModel.supported.map(\.displayName),
            ["gemma-4-e4b", "gemma-4-e2b", "LFM2-8B-A1B", "Qwen3-1.7B"]
        )
        XCTAssertEqual(
            LocalAIModel.supported.map(\.repositoryID),
            [
                "mlx-community/gemma-4-e4b-it-4bit",
                "mlx-community/gemma-4-e2b-it-4bit",
                "mlx-community/LFM2-8B-A1B-4bit",
                "mlx-community/Qwen3-1.7B-4bit",
            ]
        )
    }

    @MainActor
    func testSettingsStartWithoutASelectedModel() {
        let defaults = makeDefaults()
        let settings = LocalAIModelSettings(defaults: defaults)

        XCTAssertNil(settings.selectedModel)
        XCTAssertTrue(settings.modelStorageDirectory.path.contains("Cormac/Models"))
    }

    @MainActor
    func testSettingsRejectUnknownModelIDs() {
        let defaults = makeDefaults()
        defaults.set("not-a-real-model", forKey: LocalAIModelSettings.Key.selectedModelID.rawValue)
        let settings = LocalAIModelSettings(defaults: defaults)

        XCTAssertNil(settings.selectedModelID)
    }

    func testResolverFindsHubSnapshotStyleDownloadedModel() throws {
        let temp = try makeTemporaryDirectory()
        let model = try XCTUnwrap(LocalAIModel.model(id: "Qwen3-1.7B"))
        let modelDirectory = temp
            .appendingPathComponent("models", isDirectory: true)
            .appendingPathComponent("mlx-community", isDirectory: true)
            .appendingPathComponent("Qwen3-1.7B-4bit", isDirectory: true)
        try createMinimalModelFiles(at: modelDirectory)

        let location = LocalAIModelResolver().resolvedLocation(
            for: model,
            modelStorageDirectory: temp
        )

        XCTAssertEqual(location?.source, .downloaded)
        XCTAssertEqual(location?.url, modelDirectory)
    }

    func testResolverCanUseExistingModelFolderDirectly() throws {
        let storage = try makeTemporaryDirectory()
        let external = try makeTemporaryDirectory()
        let model = try XCTUnwrap(LocalAIModel.model(id: "gemma-4-e2b"))
        try createMinimalModelFiles(at: external)

        let location = LocalAIModelResolver().resolvedLocation(
            for: model,
            modelStorageDirectory: storage,
            externalModelDirectory: external
        )

        XCTAssertEqual(location?.source, .external)
        XCTAssertEqual(location?.url, external)
    }

    func testDownloaderProtocolCanBeExercisedWithoutNetwork() async throws {
        let model = try XCTUnwrap(LocalAIModel.model(id: "gemma-4-e4b"))
        let destination = try makeTemporaryDirectory()
        let downloader = RecordingDownloader()

        let url = try await downloader.download(model, to: destination) { progress in
            XCTAssertEqual(progress.fractionCompleted, 1)
        }

        XCTAssertEqual(url, destination.appendingPathComponent(model.id, isDirectory: true))
    }

    func testCommandSuggestionParserUsesStructuredResponse() throws {
        let suggestion = try MLXTerminalCommandSuggester.parseSuggestion(
            from: """
            COMMAND: ffmpeg -i input.mp4 output.avi
            EXPLANATION: Converts the MP4 file to AVI.
            """
        )

        XCTAssertEqual(suggestion.command, "ffmpeg -i input.mp4 output.avi")
        XCTAssertEqual(suggestion.explanation, "Converts the MP4 file to AVI.")
    }

    func testCommandSuggestionParserFallsBackToFirstCommandLine() throws {
        let suggestion = try MLXTerminalCommandSuggester.parseSuggestion(
            from: """
            ```sh
            ffmpeg -i input.mp4 output.avi
            ```
            """
        )

        XCTAssertEqual(suggestion.command, "ffmpeg -i input.mp4 output.avi")
    }

    @MainActor
    func testSettingsDefaultToLocalProvider() {
        let settings = LocalAIModelSettings(defaults: makeDefaults())

        XCTAssertEqual(settings.provider, .local)
        XCTAssertNil(settings.resolvedConfiguration())
    }

    @MainActor
    func testOpenAICompatiblePresetSeedsHostAndModel() throws {
        let settings = LocalAIModelSettings(defaults: makeDefaults())

        settings.provider = .openAICompatible
        settings.openAICompatiblePresetID = "openrouter"
        settings.openAICompatibleAPIKey = "test-key"

        let configuration = try XCTUnwrap(settings.resolvedConfiguration())
        guard case .openAICompatible(let openAIConfiguration) = configuration else {
            return XCTFail("Expected OpenAI-compatible configuration.")
        }
        XCTAssertEqual(openAIConfiguration.baseURL.absoluteString, "https://openrouter.ai/api/v1")
        XCTAssertEqual(openAIConfiguration.apiKey, "test-key")
        XCTAssertEqual(openAIConfiguration.model, "openai/gpt-4.1-mini")
    }

    @MainActor
    func testOpenAICompatibleConfigurationRequiresCompleteSettings() {
        let settings = LocalAIModelSettings(defaults: makeDefaults())

        settings.provider = .openAICompatible
        settings.openAICompatiblePresetID = "openai"

        XCTAssertNil(settings.resolvedConfiguration())
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "CormacAITests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("CormacAITests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func createMinimalModelFiles(at url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try "{}".write(to: url.appendingPathComponent("config.json"), atomically: true, encoding: .utf8)
        try "{}".write(to: url.appendingPathComponent("tokenizer.json"), atomically: true, encoding: .utf8)
        try Data([0x01]).write(to: url.appendingPathComponent("model.safetensors"))
    }
}

private struct RecordingDownloader: AIModelDownloading {
    func download(
        _ model: LocalAIModel,
        to modelStorageDirectory: URL,
        progressHandler: @Sendable @escaping (AIModelDownloadProgress) -> Void
    ) async throws -> URL {
        progressHandler(
            AIModelDownloadProgress(
                fractionCompleted: 1,
                completedUnitCount: 1,
                totalUnitCount: 1,
                throughputBytesPerSecond: nil
            )
        )
        return modelStorageDirectory.appendingPathComponent(model.id, isDirectory: true)
    }
}
