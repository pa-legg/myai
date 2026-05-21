import Foundation
import Darwin

enum DeviceFitRating: String, Sendable {
    case excellent
    case good
    case marginal
    case insufficient

    var displayName: String {
        switch self {
        case .excellent: "Excellent fit"
        case .good: "Good fit"
        case .marginal: "May be slow"
        case .insufficient: "Not recommended"
        }
    }

    var systemImage: String {
        switch self {
        case .excellent: "checkmark.circle.fill"
        case .good: "hand.thumbsup.fill"
        case .marginal: "exclamationmark.triangle.fill"
        case .insufficient: "xmark.circle.fill"
        }
    }
}

struct DeviceMemorySnapshot: Sendable {
    let physicalBytes: UInt64
    let availableBytes: UInt64

    var physicalFormatted: String {
        ByteCountFormatter.string(fromByteCount: Int64(physicalBytes), countStyle: .memory)
    }

    var availableFormatted: String {
        ByteCountFormatter.string(fromByteCount: Int64(availableBytes), countStyle: .memory)
    }
}

struct ModelDeviceFit: Sendable {
    let rating: DeviceFitRating
    let estimatedRequiredBytes: Int64
    let availableBytes: Int64
    let summary: String
    let detail: String

    var requiredFormatted: String {
        ByteCountFormatter.string(fromByteCount: estimatedRequiredBytes, countStyle: .memory)
    }
}

enum DeviceMemoryService {
  /// Snapshot of device RAM for compatibility checks.
    static func currentSnapshot() -> DeviceMemorySnapshot {
        let physical = ProcessInfo.processInfo.physicalMemory
        let available = availableMemoryBytes() ?? UInt64(Double(physical) * 0.45)
        return DeviceMemorySnapshot(physicalBytes: physical, availableBytes: available)
    }

    /// Estimates runtime RAM for a Q4_K_M-class GGUF (weights + KV cache + Metal/llama overhead).
    static func estimatedRuntimeRAM(
        parameterBillions: Double,
        contextLength: Int = 4096
    ) -> Int64 {
        let weightGBPerBillionParams = 0.62
        let weightBytes = parameterBillions * weightGBPerBillionParams * 1_000_000_000
        let contextFactor = 1.0 + (Double(contextLength) / 4096.0) * 0.4
        let runtimeMultiplier = 1.35
        return Int64(weightBytes * contextFactor * runtimeMultiplier)
    }

    static func compatibility(
        for recommendation: RecommendedModel,
        snapshot: DeviceMemorySnapshot? = nil
    ) -> ModelDeviceFit {
        let memory = snapshot ?? currentSnapshot()
        let required = estimatedRuntimeRAM(
            parameterBillions: recommendation.parameterBillions,
            contextLength: recommendation.recommendedContextLength
        )
        let available = Int64(memory.availableBytes)

        let ratio = Double(available) / Double(max(required, 1))

        let rating: DeviceFitRating
        let summary: String
        let detail: String

        switch ratio {
        case 1.35...:
            rating = .excellent
            summary = "Should run smoothly on this device."
            detail = "Available \(memory.availableFormatted) exceeds the estimated \(ByteCountFormatter.string(fromByteCount: required, countStyle: .memory)) needed."
        case 1.0..<1.35:
            rating = .good
            summary = "Likely to run well with Q4_K_M quantization."
            detail = "Your available memory should cover model weights and a 4K context window."
        case 0.82..<1.0:
            rating = .marginal
            summary = "May work but could be tight under load."
            detail = "Close other apps before loading. Consider a smaller quantization if downloads fail at runtime."
        default:
            rating = .insufficient
            summary = "This device may not have enough free RAM."
            detail = "Needs about \(ByteCountFormatter.string(fromByteCount: required, countStyle: .memory)); only \(memory.availableFormatted) is available now."
        }

        return ModelDeviceFit(
            rating: rating,
            estimatedRequiredBytes: required,
            availableBytes: available,
            summary: summary,
            detail: detail
        )
    }

    private static func availableMemoryBytes() -> UInt64? {
        let available = os_proc_available_memory()
        guard available > 0 else { return nil }
        return UInt64(available)
    }
}
