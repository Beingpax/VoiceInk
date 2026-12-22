import AppKit
import SwiftUI

struct CloudProviderManagementView: View {
    let category: ModelCatalogCategory
    let selectedProviderID: String?
    let onSelectProvider: (ProviderDescriptor) -> Void

    private var providerDescriptors: [ProviderDescriptor] {
        ProviderDescriptor.catalog.filter { category.includes($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(providerDescriptors) { descriptor in
                ProviderListRow(
                    descriptor: descriptor,
                    category: category,
                    isSelected: selectedProviderID == descriptor.id,
                    onSelect: {
                        onSelectProvider(descriptor)
                    }
                )
            }
        }
    }
}

private struct ProviderListRow: View {
    @EnvironmentObject private var aiService: AIService
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager

    let descriptor: ProviderDescriptor
    let category: ModelCatalogCategory
    let isSelected: Bool
    let onSelect: () -> Void

    private var isConfigured: Bool? {
        transcriptionModelManager.configuredCloudProviderKeys.map {
            $0.contains(descriptor.providerKey.lowercased())
        }
    }

    private var statusText: LocalizedStringKey {
        switch isConfigured {
        case true: "Connected"
        case false: "Not connected"
        case nil: "Checking…"
        }
    }

    private var statusColor: Color {
        isConfigured == true ? AppTheme.Status.positive : .secondary
    }

    private var iconName: String {
        category == .speech ? "captions.bubble.fill" : "sparkles"
    }

    private var capabilitySummary: String {
        var parts: [String] = []

        let transcriptionCount = descriptor.transcriptionModels.count
        if category == .speech && descriptor.hasTranscription {
            parts.append(
                transcriptionCount == 0
                    ? String(localized: "Transcription")
                    : transcriptionModelCountText(transcriptionCount)
            )
        }

        if category == .enhancement, let provider = descriptor.aiProvider {
            let enhancementCount = aiService.availableModels(for: provider).count
            parts.append(enhancementModelCountText(enhancementCount))
        }

        return parts.joined(separator: " · ")
    }

    private func transcriptionModelCountText(_ count: Int) -> String {
        String.localizedStringWithFormat(
            NSLocalizedString(
                "%lld Transcription models", comment: "Number of transcription models available for a provider."),
            Int64(count)
        )
    }

    private func enhancementModelCountText(_ count: Int) -> String {
        String.localizedStringWithFormat(
            NSLocalizedString(
                "%lld Enhancement models", comment: "Number of enhancement models available for a provider."),
            Int64(count)
        )
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                ProviderBrandIcon(
                    descriptor: descriptor,
                    fallbackSystemImage: iconName,
                    isSelected: isSelected,
                    size: 28,
                    iconSize: 15
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(descriptor.displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)

                    Text(capabilitySummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                ProviderStatusBadge(title: statusText, color: statusColor)

                Image(appSymbol: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
            .padding(14)
        }
        .buttonStyle(.plain)
        .background(ProviderSurface(isActive: isSelected, cornerRadius: 10))
    }

}
