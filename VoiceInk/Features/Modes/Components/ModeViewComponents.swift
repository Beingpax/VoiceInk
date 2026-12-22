import SwiftUI

struct VoiceInkButton: View {
    let title: LocalizedStringKey
    let action: () -> Void
    var isDisabled: Bool = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(isDisabled ? AppTheme.Accent.disabled : AppTheme.Accent.primary)
                )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }
}

struct ModeEmptyStateView: View {
    let action: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(appSymbol: "bolt.circle.fill")
                .font(.system(size: 48))
                .foregroundColor(.secondary)

            Text("No Modes")
                .font(.title2)
                .fontWeight(.semibold)

            Text("Add customized modes for different contexts")
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)

            VoiceInkButton(
                title: "Add New Mode",
                action: action
            )
            .frame(maxWidth: 250)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ModeConfigurationsGrid: View {
    @ObservedObject var modeManager: ModeManager
    let onEditConfig: (ModeConfig) -> Void
    @EnvironmentObject var enhancementService: AIEnhancementService

    var body: some View {
        AppGlassContainer {
            LazyVStack(spacing: 12) {
                ForEach($modeManager.configurations) { $config in
                    ConfigurationRow(
                        config: $config,
                        isEditing: false,
                        modeManager: modeManager,
                        onEditConfig: onEditConfig
                    )
                }
            }
        }
    }
}

struct DefaultModeIndicator: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(appSymbol: "checkmark.seal.fill")
                .font(.system(size: 11, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.primary)

            Text("Default")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.leading, 7)
        .padding(.trailing, 9)
        .frame(height: 24)
        .background {
            Capsule()
                .fill(AppTheme.Surface.card)
        }
        .overlay {
            Capsule()
                .strokeBorder(AppTheme.Border.control, lineWidth: 0.5)
        }
        .contentShape(Capsule())
        .help("Default mode is used when no app or website matches")
    }
}

private struct ModeShortcutIndicator: View {
    let modeID: UUID
    @State private var shortcut: Shortcut?

    private var action: ShortcutAction {
        .mode(modeID)
    }

    init(modeID: UUID) {
        self.modeID = modeID
        _shortcut = State(initialValue: ShortcutStore.shortcut(for: .mode(modeID)))
    }

    var body: some View {
        Group {
            if let shortcut {
                ShortcutVisualization(shortcut: shortcut, isRecording: false, isCompact: true)
                    .help("Mode shortcut: \(shortcut.displayString)")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Mode shortcut: \(shortcut.displayString)")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ShortcutStore.shortcutDidChange)) { notification in
            guard let changedAction = notification.object as? ShortcutAction,
                changedAction == action
            else { return }
            shortcut = ShortcutStore.shortcut(for: action)
        }
    }
}

struct ConfigurationRow: View {
    private struct TranscriptionModelMetadata {
        let label: String
        let isWarning: Bool
    }

    @Binding var config: ModeConfig
    let isEditing: Bool
    let modeManager: ModeManager
    let onEditConfig: (ModeConfig) -> Void
    @EnvironmentObject var enhancementService: AIEnhancementService
    @EnvironmentObject var transcriptionModelManager: TranscriptionModelManager
    @State private var isHovering = false
    @State private var isShowingDeleteConfirmation = false
    @State private var deletionCandidate: ModeConfig?

    private let maxAppIconsToShow = 5

    private var selectedPrompt: CustomPrompt? {
        guard let promptId = config.selectedPrompt,
            let uuid = UUID(uuidString: promptId)
        else { return nil }
        return enhancementService.allPrompts.first { $0.id == uuid }
    }

    private var transcriptionModelMetadata: TranscriptionModelMetadata {
        switch ModeRuntimeResolver.transcriptionModelResolution(
            mode: config,
            transcriptionModelManager: transcriptionModelManager
        ) {
        case .available(_, let model):
            return TranscriptionModelMetadata(
                label: model.displayName,
                isWarning: false
            )
        case .noMode, .noSelection, .modelNotFound, .unavailable:
            return TranscriptionModelMetadata(
                label: String(localized: "Unavailable"),
                isWarning: true
            )
        }
    }

    private var selectedLanguage: String? {
        if let modelName = config.selectedTranscriptionModelName,
            let model = TranscriptionModelRegistry.model(
                forSelectionKey: modelName,
                in: transcriptionModelManager.allAvailableModels
            )
        {
            let languages = TranscriptionLanguageSupport.languages(for: model)
            return TranscriptionLanguageSupport.validLanguagesOrFallback(config.transcriptionLanguages, for: model)
                .map { languages[$0] ?? $0.uppercased() }
                .joined(separator: " + ")
        }
        if let langCode = config.selectedLanguage {
            if langCode == "auto" { return String(localized: "Auto") }
            if langCode == "en" { return String(localized: "English") }

            return langCode.uppercased()
        }
        return "Default"
    }

    private var appCount: Int { return config.allAppConfigs.count }
    private var websiteCount: Int { return config.allURLConfigs.count }

    private var websiteText: String {
        if websiteCount == 0 { return "" }
        return String(localized: "\(websiteCount) Websites")
    }

    private var appText: String {
        if appCount == 0 { return "" }
        return String(localized: "\(appCount) Apps")
    }

    private var extraAppsCount: Int {
        return max(0, appCount - maxAppIconsToShow)
    }

    private var visibleAppConfigs: [AppConfig] {
        return Array(config.allAppConfigs.prefix(maxAppIconsToShow))
    }

    @ViewBuilder private var modeActions: some View {
        Button {
            onEditConfig(config)
        } label: {
            Text("Edit")
        }

        Button {
            modeManager.duplicateConfiguration(with: config.id)
        } label: {
            Text("Duplicate")
        }

        Divider()

        Button(role: .destructive) {
            deletionCandidate = config
            isShowingDeleteConfirmation = true
        } label: {
            Text("Delete")
        }
        .disabled(config.isDefault)
    }

    private var editModeIndicator: some View {
        Text("Edit")
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(AppTheme.Surface.control)
            )
            .overlay(
                Capsule()
                    .stroke(AppTheme.Border.control, lineWidth: 0.5)
            )
    }

    private var enableModeToggle: some View {
        Toggle(
            "Enable \(config.name) mode",
            isOn: Binding(
                get: { config.isEnabled },
                set: { newValue in
                    if newValue {
                        modeManager.enableConfiguration(with: config.id)
                    } else {
                        modeManager.disableConfiguration(with: config.id)
                    }
                }
            )
        )
        .toggleStyle(SwitchToggleStyle(tint: AppTheme.Accent.primary))
        .labelsHidden()
        .frame(height: 40)
        .padding(.trailing, 14)
        .padding(.top, 12)
    }

    private var cardContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    ModeIconView(icon: config.icon, size: config.icon.kind == .emoji ? 20 : 16)
                }
                .frame(width: 40, height: 40)
                .background(
                    AppCardBackground(isSelected: false, cornerRadius: AppTheme.Radius.pill)
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(config.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    HStack(spacing: 12) {
                        if appCount > 0 {
                            HStack(spacing: 4) {
                                Image(appSymbol: "app.fill")
                                    .font(.system(size: 10))
                                Text(appText)
                                    .font(.caption2)
                            }
                        }

                        if websiteCount > 0 {
                            HStack(spacing: 4) {
                                Image(appSymbol: "globe")
                                    .font(.system(size: 10))
                                Text(websiteText)
                                    .font(.caption2)
                            }
                        }
                    }
                    .padding(.top, 2)
                    .foregroundColor(.secondary)
                }

                Spacer()

                if config.isDefault {
                    DefaultModeIndicator()
                }
            }
            .padding(.trailing, config.isDefault ? 0 : 48)
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                let modelMetadata = transcriptionModelMetadata
                HStack(spacing: 4) {
                    Image(appSymbol: "waveform")
                        .font(.system(size: 10))
                    Text(modelMetadata.label)
                        .font(.caption)
                }
                .foregroundStyle(modelMetadata.isWarning ? Color.white : Color.primary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(
                            modelMetadata.isWarning
                                ? Color.red.opacity(0.80) : AppTheme.Surface.control)
                )
                .overlay(
                    Capsule()
                        .stroke(
                            modelMetadata.isWarning
                                ? Color.red.opacity(0.80) : AppTheme.Border.control,
                            lineWidth: 0.5
                        )
                )

                if let language = selectedLanguage, language != "Default" {
                    HStack(spacing: 4) {
                        Image(appSymbol: "globe")
                            .font(.system(size: 10))
                        Text(language)
                            .font(.caption)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(AppTheme.Surface.control)
                    )
                    .overlay(
                        Capsule()
                            .stroke(AppTheme.Border.control, lineWidth: 0.5)
                    )
                }

                if config.isAIEnhancementEnabled,
                    config.selectedAIProvider != AIProvider.localCLI.rawValue,
                    let modelName = config.selectedAIModel,
                    !modelName.isEmpty
                {
                    HStack(spacing: 4) {
                        Image(appSymbol: "cpu")
                            .font(.system(size: 10))
                        Text(modelName.count > 20 ? String(modelName.prefix(18)) + "..." : modelName)
                            .font(.caption)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(AppTheme.Surface.control)
                    )
                    .overlay(
                        Capsule()
                            .stroke(AppTheme.Border.control, lineWidth: 0.5)
                    )
                }

                if config.outputMode != .paste {
                    HStack(spacing: 4) {
                        Image(appSymbol: config.outputMode.iconName)
                            .font(.system(size: 10))
                        Text(config.outputMode.displayName)
                            .font(.caption)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(AppTheme.Surface.control)
                    )
                    .overlay(
                        Capsule()
                            .stroke(AppTheme.Border.control, lineWidth: 0.5)
                    )
                }

                if config.outputMode == .paste && config.autoSendKey.isEnabled {
                    HStack(spacing: 4) {
                        Image(appSymbol: "keyboard")
                            .font(.system(size: 10))
                        Text(config.autoSendKey.displayName)
                            .font(.caption)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(AppTheme.Surface.control)
                    )
                    .overlay(
                        Capsule()
                            .stroke(AppTheme.Border.control, lineWidth: 0.5)
                    )
                }
                if config.isAIEnhancementEnabled {
                    HStack(spacing: 4) {
                        Image(appSymbol: "sparkles")
                            .font(.system(size: 10))
                        Text(
                            config.selectedAIProvider == AIProvider.voiceInkRefine.rawValue
                                ? AIProvider.voiceInkRefine.rawValue
                                : selectedPrompt?.title ?? "AI"
                        )
                            .font(.caption)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(AppTheme.Surface.control)
                    )
                    .overlay(
                        Capsule()
                            .stroke(AppTheme.Border.control, lineWidth: 0.5)
                    )
                }

                ModeShortcutIndicator(modeID: config.id)

                Spacer()

                if isHovering {
                    editModeIndicator
                        .transition(.opacity)
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 16)
        }
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button {
                onEditConfig(config)
            } label: {
                cardContent
            }
            .buttonStyle(.plain)
            .help("Edit mode")
            .accessibilityLabel("Edit \(config.name) mode")

            if !config.isDefault {
                enableModeToggle
            }
        }
        .opacity(config.isEnabled ? 1.0 : 0.70)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        // Keep the switch inside the card glass; as a container sibling, its glass merges into the card's.
        .appGlassCard(isSelected: isEditing, isInteractive: true)
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
        .contextMenu {
            modeActions
        }
        .confirmationDialog(
            "Delete Mode?",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let deletionCandidate {
                    _ = modeManager.removeConfiguration(with: deletionCandidate.id)
                }
                deletionCandidate = nil
            }
            Button("Cancel", role: .cancel) {
                deletionCandidate = nil
            }
        } message: {
            if let deletionCandidate {
                Text(
                    String(
                        format: String(localized: "Are you sure you want to delete '%@'? This action cannot be undone."),
                        deletionCandidate.name
                    )
                )
            }
        }
    }

}

struct ModeAppIcon: View {
    let bundleId: String

    var body: some View {
        if let icon = TriggerAppIconCache.shared.icon(for: bundleId) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 20, height: 20)
        } else {
            Image(appSymbol: "app.fill")
                .font(.system(size: 14))
                .foregroundColor(.secondary)
                .frame(width: 20, height: 20)
        }
    }
}

struct AppGridItem: View {
    let app: (url: URL, name: String, bundleId: String, icon: NSImage)
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(nsImage: app.icon)
                    .resizable()
                    .frame(width: 40, height: 40)
                    .cornerRadius(8)
                    .shadow(color: Color(NSColor.shadowColor).opacity(0.1), radius: 2, x: 0, y: 1)
                Text(app.name)
                    .font(.system(size: 10))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(height: 28)
            }
            .frame(width: 80, height: 80)
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isSelected ? AppTheme.Accent.fillSubtle : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? AppTheme.Accent.primary : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
