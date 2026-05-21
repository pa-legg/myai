import SwiftUI
import SwiftData

struct RecommendedModelRowView: View {
    let recommendation: RecommendedModel
    let deviceMemory: DeviceMemorySnapshot
    let isDownloading: Bool
    let phase: RecommendedDownloadPhase?
    let fileName: String?
    let isInstalled: Bool
    let onDownload: () -> Void

    private var fit: ModelDeviceFit {
        recommendation.deviceFit(snapshot: deviceMemory)
    }

    private var downloadProgress: Double {
        guard let phase else { return 0 }
        switch phase {
        case .downloading(_, let value): return value
        case .importing: return 1
        case .completed: return 1
        default: return 0
        }
    }

    var body: some View {
        Button(action: onDownload) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(recommendation.marketingName)
                            .font(.headline)
                        ModelFitBadge(fit: fit)
                    }

                    Spacer()

                    if isInstalled {
                        Label("Added", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    } else if isDownloading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.down.circle")
                            .foregroundStyle(YouAITheme.accent)
                    }
                }

                HStack(spacing: 12) {
                    Label("~\(recommendation.estimatedDownloadFormatted)", systemImage: "arrow.down.circle")
                    Label("~\(fit.requiredFormatted) RAM", systemImage: "memorychip")
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Text(fit.summary)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(fit.rating == .insufficient || fit.rating == .marginal ? .orange : .primary)

                Text(recommendation.repoID)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.leading)

                Text(recommendation.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)

                Text(recommendation.capabilityLabel)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(YouAITheme.accentSecondary)

                if let notes = recommendation.notes {
                    Text(notes)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if isDownloading, let phase {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(phase.statusText)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(phase.isFailed ? .red : YouAITheme.accent)

                        if let fileName, !phase.isFailed {
                            Text(fileName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        if case .listing = phase {
                            ProgressView()
                        } else if !phase.isFailed {
                            ProgressView(value: downloadProgress)
                                .tint(YouAITheme.accent)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isInstalled || isDownloading || !recommendation.isChatModel)
        .opacity(recommendation.isChatModel ? 1 : 0.72)
    }
}

enum ModelDownloadSupport {
    @MainActor
    static func download(
        _ rec: RecommendedModel,
        installedModels: [LLMModelConfiguration],
        modelContext: ModelContext,
        activeDownloadID: Binding<String?>,
        downloadPhase: Binding<RecommendedDownloadPhase?>
    ) {
        guard rec.isChatModel else { return }
        guard activeDownloadID.wrappedValue == nil else { return }
        if installedModels.contains(where: { $0.huggingFaceRepoID == rec.repoID }) { return }

        activeDownloadID.wrappedValue = rec.id
        downloadPhase.wrappedValue = .listing
        Task {
            do {
                let config = try await HuggingFaceService.shared.downloadRecommendedModel(rec) { phase in
                    Task { @MainActor in
                        downloadPhase.wrappedValue = phase
                    }
                }

                await MainActor.run {
                    modelContext.insert(config)
                    try? modelContext.save()
                    downloadPhase.wrappedValue = .completed
                }

                try? await Task.sleep(for: .seconds(1.2))
                await MainActor.run {
                    activeDownloadID.wrappedValue = nil
                    downloadPhase.wrappedValue = nil
                }
            } catch {
                await MainActor.run {
                    downloadPhase.wrappedValue = .failed(error.localizedDescription)
                }
                try? await Task.sleep(for: .seconds(2.5))
                await MainActor.run {
                    activeDownloadID.wrappedValue = nil
                    downloadPhase.wrappedValue = nil
                }
            }
        }
    }
}
