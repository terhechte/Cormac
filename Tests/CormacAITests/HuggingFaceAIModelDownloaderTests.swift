@testable import CormacAI
import Foundation
import XCTest

final class HuggingFaceAIModelDownloaderTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("model-validate-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func write(_ name: String, bytes: Int) throws {
        let data = Data(repeating: 0, count: bytes)
        try data.write(to: directory.appendingPathComponent(name))
    }

    func testValidSnapshotPasses() throws {
        try write("config.json", bytes: 10)
        try write("tokenizer.json", bytes: 10)
        try write("model.safetensors", bytes: 1024)
        XCTAssertNoThrow(try HuggingFaceAIModelDownloader().validateSnapshot(at: directory))
    }

    func testEmptyDirectoryFails() {
        XCTAssertThrowsError(try HuggingFaceAIModelDownloader().validateSnapshot(at: directory)) { error in
            guard case AIModelDownloadError.incompleteDownload = error else {
                return XCTFail("Expected incompleteDownload, got \(error)")
            }
        }
    }

    func testMissingWeightsFails() throws {
        try write("config.json", bytes: 10)
        try write("tokenizer.json", bytes: 10)
        XCTAssertThrowsError(try HuggingFaceAIModelDownloader().validateSnapshot(at: directory))
    }

    func testZeroByteWeightsFail() throws {
        try write("config.json", bytes: 10)
        try write("model.safetensors", bytes: 0)
        XCTAssertThrowsError(try HuggingFaceAIModelDownloader().validateSnapshot(at: directory))
    }

    func testLeftoverIncompleteFileFails() throws {
        try write("config.json", bytes: 10)
        try write("model.safetensors", bytes: 1024)
        try write("model.safetensors.incomplete", bytes: 16)
        XCTAssertThrowsError(try HuggingFaceAIModelDownloader().validateSnapshot(at: directory))
    }
}
