import SwiftUI

struct DeviceMemorySummaryView: View {
    let snapshot: DeviceMemorySnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("This device", systemImage: "memorychip")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(YouAITheme.accent)

            HStack {
                memoryStat(title: "Total RAM", value: snapshot.physicalFormatted)
                Spacer()
                memoryStat(title: "Available now", value: snapshot.availableFormatted)
            }

            Text("Compatibility ratings compare available RAM to estimated runtime needs (Q4_K_M weights + 4K context). Close other apps for best results.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func memoryStat(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
        }
    }
}

struct ModelFitBadge: View {
    let fit: ModelDeviceFit

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: fit.rating.systemImage)
            Text(fit.rating.displayName)
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.12), in: Capsule())
    }

    private var color: Color {
        switch fit.rating {
        case .excellent, .good: .green
        case .marginal: .orange
        case .insufficient: .red
        }
    }
}
