import SwiftUI

struct AboutView: View {
    var body: some View {
        List {
            Section {
                HStack(spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(YouAITheme.heroGradient)
                            .frame(width: 72, height: 72)
                        Image(systemName: "sparkles")
                            .font(.largeTitle.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(YouAIBranding.name)
                            .font(.title2.weight(.semibold))
                        Text("Private on-device AI chat")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 8)
            }

            Section("Developer") {
                LabeledContent("Created by", value: YouAIBranding.authorName)

                Link(destination: YouAIBranding.websiteURL) {
                    HStack {
                        Label("pa-legg.github.io", systemImage: "link")
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                Text("\(YouAIBranding.name) runs language models entirely on your device. Your conversations and documents are not sent to cloud AI services.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack {
        AboutView()
    }
}
