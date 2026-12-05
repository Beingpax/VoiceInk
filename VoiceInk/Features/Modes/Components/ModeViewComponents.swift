import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ModeCatalogList: View {
    @ObservedObject var modeManager: ModeManager
    let onAdd: () -> Void
    let onEdit: (ModeConfig) -> Void
    let onDelete: (ModeConfig) -> Void

    @State private var draggedModeID: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionHeader

            VStack(spacing: 0) {
                ForEach(Array(modeManager.configurations.enumerated()), id: \.element.id) { index, config in
                    ModeCatalogRow(
                        config: config,
                        isDragged: draggedModeID == config.id,
                        modeManager: modeManager,
                        onEdit: { onEdit(config) },
                        onDelete: { onDelete(config) }
                    )
                    // Each row owns its divider so moves don't shift lines.
                    .overlay(alignment: .top) {
                        if index > 0 {
                            Divider()
                                .opacity(0.6)
                        }
                    }
                    .onDrag {
                        draggedModeID = config.id
                        return NSItemProvider(object: config.id.uuidString as NSString)
                    } preview: {
                        // The dimmed row already shows what's moving.
                        Color.clear.frame(width: 1, height: 1)
                    }
                    .onDrop(
                        of: [UTType.text],
                        delegate: ModeRowDropDelegate(
                            item: config,
                            modeManager: modeManager,
                            draggedModeID: $draggedModeID
                        )
                    )
                }
            }
            .appGroupedCard()

            quickSwitchTip
                .padding(.top, 9)
        }
        .onDrop(of: [UTType.text], delegate: ModeDropResetDelegate(draggedModeID: $draggedModeID))
        .task(id: draggedModeID) {
            // A drag dropped outside the list never reaches a drop delegate, so clear it on mouse up.
            while draggedModeID != nil, (try? await Task.sleep(for: .milliseconds(250))) != nil {
                if NSEvent.pressedMouseButtons & 1 == 0 { draggedModeID = nil }
            }
        }
    }

    private var sectionHeader: some View {
        HStack(spacing: 7) {
            Text("Modes")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.Text.secondary)

            Text(verbatim: "\(modeManager.configurations.count)")
                .font(.system(size: 12))
                .monospacedDigit()
                .foregroundStyle(AppTheme.Text.muted)

            Spacer(minLength: 8)

            CatalogAddButton(title: "New Mode", action: onAdd)
                .help("Add a new mode")
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 24)
    }

    private var quickSwitchTip: some View {
        HStack(spacing: 7) {
            Image(systemName: "keyboard")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.Text.muted)
            Text("During recording, press Option + 1-9 to switch modes quickly.")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.Text.secondary)
        }
        .padding(.horizontal, 4)
    }
}

struct ModeCatalogRow: View {
    let config: ModeConfig
    let isDragged: Bool
    let modeManager: ModeManager
    let onEdit: () -> Void
    let onDelete: () -> Void

    @EnvironmentObject private var enhancementService: AIEnhancementService
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager
    @State private var isHovered = false

    private let maxAppIcons = 3

    var body: some View {
        HStack(spacing: ModelCatalogLayout.columnSpacing) {
            HStack(spacing: 11) {
                ModeIconTile(icon: config.icon, size: ModelCatalogLayout.tileSize)

                VStack(alignment: .leading, spacing: 2) {
                    Text(config.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppTheme.Text.primary)
                        .lineLimit(1)

                    subtitle
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .opacity(config.isEnabled ? 1 : 0.5)

            triggers

            status
                .frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, ModelCatalogLayout.rowInset)
        .frame(minHeight: ModelCatalogLayout.rowHeight)
        .background(isHovered ? AppTheme.Surface.subtle : .clear)
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
        .onHover { isHovered = $0 }
        .opacity(isDragged ? 0.45 : 1)
        .animation(.smooth(duration: 0.16), value: isDragged)
        .contextMenu { actions }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: config.name))
        .accessibilityAction(named: Text("Edit"), onEdit)
    }

    private var subtitle: some View {
        HStack(spacing: 10) {
            if isModelUnavailable {
                Label("Model unavailable", systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(.titleAndIcon)
                    .foregroundStyle(AppTheme.Status.warningStrong)
                    .fixedSize()
            }
            ForEach(Array(subtitleParts.enumerated()), id: \.offset) { _, part in
                HStack(spacing: 3) {
                    Image(systemName: part.icon)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(AppTheme.Text.muted)
                    Text(verbatim: part.text)
                }
                .layoutPriority(part.priority)
            }
        }
        .font(.system(size: 11.5))
        .foregroundStyle(AppTheme.Text.secondary)
        .lineLimit(1)
    }

    private var isModelUnavailable: Bool {
        if case .available = ModeRuntimeResolver.transcriptionModelResolution(
            mode: config,
            transcriptionModelManager: transcriptionModelManager
        ) {
            return false
        }
        return true
    }

    private struct SubtitlePart {
        let icon: String
        let text: String
        // Lower truncates first.
        var priority: Double = 1
    }

    // Matches the editor's order.
    private var subtitleParts: [SubtitlePart] {
        var parts: [SubtitlePart] = []

        if case .available(_, let model) = ModeRuntimeResolver.transcriptionModelResolution(
            mode: config,
            transcriptionModelManager: transcriptionModelManager
        ) {
            parts.append(SubtitlePart(icon: "waveform", text: model.displayName, priority: 0))
        }

        if let language = languageName {
            parts.append(SubtitlePart(icon: "globe", text: language))
        }

        if config.isAIEnhancementEnabled {
            parts.append(SubtitlePart(icon: "sparkles", text: aiModelName ?? String(localized: "AI"), priority: 0.5))
            if let prompt = selectedPrompt {
                parts.append(SubtitlePart(icon: "text.quote", text: prompt.title))
            }
        }

        if config.outputMode != .paste {
            parts.append(SubtitlePart(icon: config.outputMode.iconName, text: config.outputMode.displayName))
        } else if config.autoSendKey.isEnabled {
            parts.append(SubtitlePart(icon: "return", text: config.autoSendKey.displayName))
        }

        return parts
    }

    private var aiProvider: AIProvider? {
        config.selectedAIProvider.flatMap(AIProvider.init(rawValue:))
    }

    private var aiModelName: String? {
        guard let provider = aiProvider else { return nil }
        switch provider {
        case .voiceInkRefine:
            return VoiceInkRefineService.resolvedModelName(config.selectedAIModel)
        case .localCLI:
            return provider.rawValue
        default:
            guard let model = config.selectedAIModel, !model.isEmpty else { return provider.rawValue }
            // Drop vendor prefix, e.g. "meta-llama/".
            return model.split(separator: "/").last.map(String.init) ?? model
        }
    }

    // Refine has no prompt.
    private var selectedPrompt: CustomPrompt? {
        guard aiProvider != .voiceInkRefine,
            let promptId = config.selectedPrompt,
            let uuid = UUID(uuidString: promptId)
        else { return nil }
        return enhancementService.allPrompts.first { $0.id == uuid }
    }

    private var languageName: String? {
        guard let languageCode = config.selectedLanguage else { return nil }
        var code = languageCode
        var resolvedModel: (any TranscriptionModel)?
        if let modelName = config.selectedTranscriptionModelName,
            let model = TranscriptionModelRegistry.model(
                forSelectionKey: modelName,
                in: transcriptionModelManager.allAvailableModels
            )
        {
            resolvedModel = model
            code = TranscriptionLanguageSupport.validLanguageOrFallback(
                languageCode, for: model, realtimeEnabled: config.isRealtimeTranscriptionEnabled)
        }

        // Auto is the default, so hide it.
        if code == "auto" { return nil }
        if code == "en" { return String(localized: "English") }
        if let model = resolvedModel,
            let name = TranscriptionLanguageSupport.languages(
                for: model, realtimeEnabled: config.isRealtimeTranscriptionEnabled)[code]
        {
            return name
        }
        return code.uppercased()
    }

    private var triggers: some View {
        HStack(spacing: 10) {
            ModeShortcutIndicator(modeID: config.id)
            triggerIcons
        }
        .opacity(config.isEnabled ? 1 : 0.5)
    }

    @ViewBuilder
    private var triggerIcons: some View {
        let apps = config.allAppConfigs
        let websiteCount = config.allURLConfigs.count

        if !apps.isEmpty || websiteCount > 0 {
            let visibleApps = Array(apps.prefix(maxAppIcons))
            // Extra websites share the globe tile.
            let hiddenCount = (apps.count - visibleApps.count) + max(0, websiteCount - 1)

            HStack(spacing: -6) {
                ForEach(visibleApps) { app in
                    ModeTriggerTile {
                        ModeAppIcon(bundleId: app.bundleIdentifier, size: 17)
                    }
                }
                if websiteCount > 0 {
                    ModeTriggerTile {
                        Image(systemName: "globe")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppTheme.Text.secondary)
                    }
                }
                if hiddenCount > 0 {
                    ModeTriggerTile {
                        Text(verbatim: "+\(hiddenCount)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.Text.secondary)
                            .padding(.horizontal, 4)
                    }
                }
            }
            .help(triggerHelp)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: triggerHelp))
        }
    }

    private var triggerHelp: String {
        let names = config.allAppConfigs.map(\.appName) + config.allURLConfigs.map(\.url)
        return names.joined(separator: ", ")
    }

    @ViewBuilder
    private var status: some View {
        if config.isDefault {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                Text("Default")
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(AppTheme.Text.secondary)
            .help("Default mode is used when no app or website matches")
        } else {
            SettingsSwitch(
                isOn: Binding(
                    get: { config.isEnabled },
                    set: { isOn in
                        if isOn {
                            modeManager.enableConfiguration(with: config.id)
                        } else {
                            modeManager.disableConfiguration(with: config.id)
                        }
                    }
                )
            )
            .help(config.isEnabled ? String(localized: "Turn off this mode") : String(localized: "Turn on this mode"))
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button("Edit", action: onEdit)

        Button("Duplicate") {
            modeManager.duplicateConfiguration(with: config.id)
        }

        if !config.isDefault {
            Button("Set as Default") {
                withAnimation(.smooth(duration: 0.2)) {
                    modeManager.setAsDefault(configId: config.id)
                }
            }
        }

        Divider()

        Button("Delete", role: .destructive, action: onDelete)
            .disabled(config.isDefault)
    }
}

struct ModeIconTile: View {
    let icon: ModeIcon
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: max(7, size * 0.25), style: .continuous)

        ModeIconView(icon: icon, size: icon.kind == .emoji ? size * 0.55 : size * 0.46)
            .frame(width: size, height: size)
            .background(shape.fill(AppTheme.Surface.control))
            .overlay(shape.stroke(AppTheme.Border.control.opacity(0.35), lineWidth: 1))
            .accessibilityHidden(true)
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

struct ModeAppIcon: View {
    let bundleId: String
    var size: CGFloat = 20

    var body: some View {
        if let icon = TriggerAppIconCache.shared.icon(for: bundleId) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Image(systemName: "app.fill")
                .font(.system(size: size * 0.7))
                .foregroundColor(AppTheme.Text.secondary)
                .frame(width: size, height: size)
        }
    }
}

private struct ModeTriggerTile<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)

        content
            .frame(minWidth: 24)
            .frame(height: 24)
            .background(shape.fill(AppTheme.Surface.control))
            .overlay(shape.strokeBorder(AppTheme.Border.control.opacity(0.6), lineWidth: 0.5))
            .shadow(color: AppTheme.Shadow.soft, radius: 1.5, x: -1, y: 0)
    }
}

private struct ModeRowDropDelegate: DropDelegate {
    let item: ModeConfig
    let modeManager: ModeManager
    @Binding var draggedModeID: UUID?

    func dropEntered(info: DropInfo) {
        guard let draggedModeID,
            draggedModeID != item.id,
            let fromIndex = modeManager.configurations.firstIndex(where: { $0.id == draggedModeID }),
            let toIndex = modeManager.configurations.firstIndex(where: { $0.id == item.id })
        else {
            return
        }

        withAnimation(.smooth(duration: 0.18)) {
            modeManager.moveConfigurations(
                fromOffsets: IndexSet(integer: fromIndex),
                toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex
            )
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedModeID = nil
        return true
    }
}

private struct ModeDropResetDelegate: DropDelegate {
    @Binding var draggedModeID: UUID?

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedModeID = nil
        return true
    }
}
