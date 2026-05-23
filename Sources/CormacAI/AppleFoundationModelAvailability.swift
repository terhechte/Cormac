import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

public enum AppleFoundationModelAvailability: Equatable, Sendable {
    case available
    case unavailable(String)

    public var isAvailable: Bool {
        if case .available = self {
            return true
        }
        return false
    }

    public var displayReason: String {
        switch self {
        case .available:
            return "Apple Intelligence is available on this Mac."
        case .unavailable(let reason):
            return reason
        }
    }

    public static func current() -> AppleFoundationModelAvailability {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            let model = SystemLanguageModel.default
            switch model.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                return .unavailable(description(for: reason))
            }
        }
        #endif
        return .unavailable("Apple Intelligence command composition requires macOS 26 or newer.")
    }

    #if canImport(FoundationModels)
    @available(macOS 26, *)
    private static func description(for reason: SystemLanguageModel.Availability.UnavailableReason) -> String {
        switch reason {
        case .deviceNotEligible:
            return "This Mac is not eligible to run Apple Intelligence models."
        case .appleIntelligenceNotEnabled:
            return "Apple Intelligence is not enabled in System Settings."
        case .modelNotReady:
            return "Apple Intelligence model assets are not ready yet."
        @unknown default:
            return "Apple Intelligence availability is unknown."
        }
    }
    #endif
}
