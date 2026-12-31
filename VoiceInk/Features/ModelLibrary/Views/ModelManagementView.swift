import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ModelManagementView: View {
    @EnvironmentObject private var aiService: AIService
    @EnvironmentObject private var whisperModelManager: WhisperModelManager
    @EnvironmentObject private var fluidAudioModelManager: FluidAudioModelManager
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager
    @EnvironmentObject private var navigation: MainWindowNavigation
    @ObservedObject private var transcribeCppModelManager = TranscribeCppModelManager.shared
    @ObservedObject private var tinyASRModelManager = TinyASRModelManager.shared
    // Observed so either Refine model's download progress redraws the catalog.
    @ObservedObject private var refineMini = VoiceInkRefineService.mini
    @ObservedObject private var refineV1 = VoiceInkRefineService.v1
    @ObservedObject private var warmupCoordinator = WhisperModelWarmupCoordinator.shared
    @StateObject private var customModelManager = CustomCloudModelManager.shared
    @StateObject private var customAIProviderManager = CustomAIProviderManager.shared

    /// nil means All.
    @State private var selectedScope: ModelCatalogScope? = .local
    @State private var showsAllLocalModels = false
    @State private var searchText = ""
    @State private var activePanel: ModelManagementPanel?
    @State private var pendingDeletion: PendingDeletion?
    /// Bumped when an API key changes, since key storage isn't observable.
    @State private var providerKeyRevision = 0

    private enum ModelManagementPanel {
        case settings
        case localModel(name: String)
        case refine(VoiceInkRefineModel)
        case ollama
        case localCLI
        case cloudProvider(ProviderDescriptor)
        case customTranscriptionModel(CustomCloudModel?)
        case customEnhancementModel(CustomAIProviderConfig?)

        /// The catalog row this panel belongs to, so the row stays highlighted.
        var itemID: String? {
            switch self {
            case .settings: return nil
            case .localModel(let name): return ModelCatalogItem.localModelID(named: name)
            case .refine(let model): return ModelCatalogItem.refine(model).id
            case .ollama: return ModelCatalogItem.ollama.id
            case .localCLI: return ModelCatalogItem.localCLI.id
            case .cloudProvider(let descriptor): return ModelCatalogItem.provider(descriptor).id
            case .customTranscriptionModel(let model): return model.map { ModelCatalogItem.customTranscription($0).id }
            case .customEnhancementModel(let provider): return provider.map { ModelCatalogItem.customEnhancement($0).id }
            }
        }

        var isSettings: Bool {
            if case .settings = self { return true }
            return false
        }
    }

    private struct PendingDeletion {
        let title: String
        let message: String
        let action: () -> Void
    }

    // MARK: - Data

    private var controller: LocalModelController {
        LocalModelController(
            whisperModelManager: whisperModelManager,
            fluidAudioModelManager: fluidAudioModelManager,
            transcribeCppModelManager: transcribeCppModelManager,
            tinyASRModelManager: tinyASRModelManager,
            warmupCoordinator: warmupCoordinator
        )
    }

    private var localModels: [any TranscriptionModel] {
        let models = transcriptionModelManager.allAvailableModels.filter {
            ($0.provider == .whisper || $0.provider == .nativeApple || $0.provider == .fluidAudio
                || $0.provider == .transcribeCpp || $0.provider == .tinyASR)
                && transcriptionModelManager.isAvailableOnCurrentOS($0)
        }
        return models.filter { $0.provider == .nativeApple } + models.filter { $0.provider != .nativeApple }
    }

    private var builder: ModelCatalogBuilder {
        _ = providerKeyRevision
        return ModelCatalogBuilder(
            localModels: localModels,
            providers: ProviderDescriptor.catalog,
            customTranscriptionModels: customModelManager.customModels,
            customEnhancementModels: customAIProviderManager.providers,
            controller: controller,
            isProviderConnected: isConnected,
            enhancementModels: { aiService.availableModels(for: $0) }
        )
    }

    private func isConnected(_ descriptor: ProviderDescriptor) -> Bool {
        APIKeyManager.shared.hasAPIKey(forProvider: descriptor.providerKey)
    }

    private func openCatalogItem(_ focus: ModelCatalogFocus) {
        selectedScope = nil
        switch focus {
        case .localModel(let name):
            showsAllLocalModels = true
            activePanel = .localModel(name: name)
        case .provider(let key):
            if let descriptor = ProviderDescriptor.catalog.first(where: { $0.providerKey == key }) {
                activePanel = .cloudProvider(descriptor)
            }
        case .customTranscription(let id):
            if let model = CustomCloudModelManager.shared.customModels.first(where: { $0.id == id }) {
                activePanel = .customTranscriptionModel(model)
            }
        }
    }

    // MARK: - Body

    var body: some View {
        let builder = self.builder
        let sections = builder.sections(
            scope: selectedScope, query: searchText, showsAllLocalModels: showsAllLocalModels)

        // Plain header above the list, as on the Settings pages.
        VStack(spacing: 0) {
            headerSection
            scopeBar(builder)

            ScrollViewReader { proxy in
                ScrollView {
                    // A plain stack: lazy stacks stutter when rows animate in and out.
                    VStack(alignment: .leading, spacing: 18) {
                        if SystemArchitecture.isIntelMac && (selectedScope == nil || selectedScope == .local) {
                            intelMacWarningBanner
                        }

                        if sections.isEmpty {
                            emptyState
                        } else {
                            ForEach(sections) { section in
                                sectionView(section, scrollProxy: proxy)
                                    .id(section.id)
                            }
                        }
                    }
                    .padding(.horizontal, ModelCatalogLayout.horizontalInset)
                    .padding(.top, 6)
                    .padding(.bottom, Self.footerHeight + QuickPanelMetrics.fadeLength + 12)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .bottom) {
            QuickPanelScrollEdge(
                edge: .bottom,
                contentHeight: Self.footerHeight,
                leadingBleed: SidebarLayout.trailingRadius
            ) {
                footer
            }
        }
        .frame(minWidth: 600, minHeight: 500)
        .sidePanel(
            isPresented: .init(
                get: { activePanel != nil },
                set: { if !$0 { closePanel() } }
            )
        ) {
            panelContent
        }
        // Search opens the settings panel; the panel picks the tab and clears the request.
        .onChange(of: navigation.modelSettingsRequest, initial: true) { _, request in
            if request != nil, activePanel?.isSettings != true {
                activePanel = .settings
            }
        }
        .onChange(of: navigation.modelFocusRequest, initial: true) { _, focus in
            guard let focus else { return }
            navigation.modelFocusRequest = nil
            openCatalogItem(focus)
        }
        .onChange(of: navigation.modelCatalogScopeRequest, initial: true) { _, scope in
            guard let scope else { return }
            navigation.modelCatalogScopeRequest = nil
            activePanel = nil
            selectedScope = scope
        }
        .alert(
            pendingDeletion?.title ?? "",
            isPresented: .init(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            presenting: pendingDeletion
        ) { deletion in
            Button("Delete", role: .destructive, action: deletion.action)
            Button("Cancel", role: .cancel) {}
        } message: { deletion in
            Text(deletion.message)
        }
        .onReceive(NotificationCenter.default.publisher(for: .aiProviderKeyChanged)) { _ in
            providerKeyRevision += 1
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        AppScreenHeader(
            title: "AI Models",
            infoMessage: "Not sure which models to use? See the ones we recommend.",
            infoURL: DocsLink.recommendedModels
        ) {
            GlassIconButton(
                systemImage: "gearshape",
                help: "Model Settings",
                isActive: activePanel?.isSettings == true
            ) {
                activePanel = activePanel?.isSettings == true ? nil : .settings
            }
        }
    }

    private func scopeBar(_ builder: ModelCatalogBuilder) -> some View {
        HStack(spacing: 10) {
            // Scrolls sideways if the open search field leaves too little room.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    CatalogScopePill(title: "All", count: builder.totalCount, isSelected: selectedScope == nil) {
                        selectedScope = nil
                    }

                    ForEach(ModelCatalogScope.allCases) { item in
                        CatalogScopePill(
                            title: item.title,
                            count: builder.count(for: item),
                            isSelected: selectedScope == item
                        ) {
                            selectedScope = item
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)

            CatalogExpandableSearch(text: $searchText)
        }
        .padding(.horizontal, ModelCatalogLayout.horizontalInset)
        .padding(.bottom, 14)
    }

    // MARK: - Sections

    private func sectionView(_ section: ModelCatalogSection, scrollProxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Text(section.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.secondary)

                Text(verbatim: "\(section.items.count)")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.Text.muted)

                Spacer(minLength: 8)

                if let addAction = section.addAction {
                    addButtons(addAction)
                }
            }
            .padding(.horizontal, 4)
            .frame(minHeight: 24)

            VStack(spacing: 0) {
                if section.items.isEmpty {
                    Text("No custom models yet")
                        .font(.system(size: 12.5))
                        .foregroundStyle(AppTheme.Text.muted)
                        .frame(maxWidth: .infinity, minHeight: ModelCatalogLayout.rowHeight)
                } else {
                    ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                        // Each row owns its divider so removals don't shift lines.
                        row(for: item)
                            .overlay(alignment: .top) {
                                if index > 0 {
                                    Divider()
                                        .opacity(0.6)
                                }
                            }
                            .transition(.opacity)
                    }
                }

                if section.id == ModelCatalogSection.localTranscriptionID && section.isExpandable && showsAllLocalModels {
                    Divider()
                        .opacity(0.6)
                    importRow
                        .transition(.opacity)
                }

                if section.isExpandable {
                    Divider()
                        .opacity(0.6)
                    expandButton(hiddenCount: section.hiddenCount) {
                        // Keep the section in view as it shrinks.
                        scrollProxy.scrollTo(section.id, anchor: .top)
                    }
                }
            }
            .appGroupedCard()
        }
    }

    private var importRow: some View {
        HStack(spacing: 11) {
            CatalogIconTile(icon: .symbol("square.and.arrow.down"), size: ModelCatalogLayout.tileSize)

            VStack(alignment: .leading, spacing: 2) {
                Text("Import Whisper Model")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.primary)
                Text("Add a fine-tuned Whisper model from a ggml .bin file")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.Text.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 12)

            Button(action: presentImportPanel) {
                Text("Choose File…")
            }
            .glassSecondaryButton()
            .fixedSize()
        }
        .padding(.horizontal, ModelCatalogLayout.rowInset)
        .frame(minHeight: ModelCatalogLayout.rowHeight)
    }

    private func expandButton(hiddenCount: Int, onCollapse: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.smooth(duration: 0.35)) {
                if showsAllLocalModels {
                    showsAllLocalModels = false
                    onCollapse()
                } else {
                    showsAllLocalModels = true
                }
            }
        } label: {
            HStack(spacing: 6) {
                if showsAllLocalModels {
                    Text("Show Fewer")
                } else {
                    Text("Show All Models")
                    Text("\(hiddenCount) more")
                        .foregroundStyle(AppTheme.Text.muted)
                }
                Image(systemName: showsAllLocalModels ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9.5, weight: .bold))
            }
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(AppTheme.Accent.primary)
            .frame(maxWidth: .infinity, minHeight: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func addButtons(_ action: ModelCatalogSection.AddAction) -> some View {
        switch action {
        case .transcription:
            CatalogAddButton(title: "Add") {
                activePanel = .customTranscriptionModel(nil)
            }
            .help("Add a custom transcription model")
        case .enhancement:
            CatalogAddButton(title: "Add") {
                activePanel = .customEnhancementModel(nil)
            }
            .help("Add a custom enhancement model")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 26))
                .foregroundStyle(AppTheme.Text.muted)
            Text("Nothing matches")
                .font(.system(size: 14, weight: .medium))
            Text("Try another search.")
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.Text.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }

    // MARK: - Rows

    @ViewBuilder
    private func row(for item: ModelCatalogItem) -> some View {
        let isSelected = activePanel?.itemID == item.id

        switch item {
        case .localModel(let model):
            localModelRow(model, isSelected: isSelected)
        case .refine(let model):
            refineRow(model, isSelected: isSelected)
        case .ollama:
            ollamaRow(isSelected: isSelected)
        case .localCLI:
            localCLIRow(isSelected: isSelected)
        case .provider(let descriptor):
            providerRow(descriptor, isSelected: isSelected)
        case .customTranscription(let model):
            ModelCatalogRow(
                leading: .icon(.symbol("slider.horizontal.3")),
                title: model.displayName,
                subtitle: "\(model.modelName) · \(Self.host(of: model.apiEndpoint))",
                isSelected: isSelected,
                onOpen: { activePanel = .customTranscriptionModel(model) }
            ) {
                customMenu(
                    onEdit: { activePanel = .customTranscriptionModel(model) },
                    onDelete: { confirmDeleteCustomModel(model) }
                )
            }
        case .customEnhancement(let provider):
            ModelCatalogRow(
                leading: .icon(.symbol("slider.horizontal.3")),
                title: provider.name,
                subtitle: provider.modelName.isEmpty
                    ? String(localized: "No model configured")
                    : "\(provider.modelName) · \(Self.host(of: provider.baseURL))",
                isSelected: isSelected,
                onOpen: { activePanel = .customEnhancementModel(provider) }
            ) {
                customMenu(
                    onEdit: { activePanel = .customEnhancementModel(provider) },
                    onDelete: { confirmDeleteCustomEnhancementModel(provider) }
                )
            }
        }
    }

    private func localModelRow(_ model: any TranscriptionModel, isSelected: Bool) -> some View {
        let controller = self.controller
        let specs = controller.specs(for: model)
        let family = LocalModelFamily(model: model)

        return ModelCatalogRow(
            leading: .icon(family.icon),
            title: model.displayName,
            subtitle: "\(family.publisher) · \(model.catalogLanguageLabel)",
            isRecommended: RecommendedLocalModels.sealed.contains(model.name),
            size: specs.sizeText,
            isSelected: isSelected,
            onOpen: { activePanel = .localModel(name: model.name) }
        ) {
            if let upgradable = model as? TranscribeCppModel,
                controller.state(for: model) == .downloaded,
                controller.transcribeCppModelManager.metalUpgrade(for: upgradable) != nil
            {
                CatalogRowButton(title: "Upgrade") {
                    controller.transcribeCppModelManager.startMetalUpgrade(upgradable)
                }
                .help("A faster engine for this model runs on your Mac's GPU")
            } else {
                localStatus(
                    controller.state(for: model),
                    download: { controller.download(model) },
                    cancel: { controller.cancelDownload(model) }
                )
            }
        }
    }

    private func refineRow(_ model: VoiceInkRefineModel, isSelected: Bool) -> some View {
        let service = VoiceInkRefineService.service(for: model)

        return ModelCatalogRow(
            leading: .icon(.appIcon),
            title: model.displayName,
            subtitle: model.isRecommended
                ? String(localized: "VoiceInk · Turns raw dictation into clean text")
                : String(localized: "VoiceInk · Best quality, for Macs with 16 GB or more"),
            isRecommended: model.isRecommended,
            size: LocalModelSpecs.refine(model).sizeText,
            isSelected: isSelected,
            onOpen: { activePanel = .refine(model) }
        ) {
            if service.canUpgrade, controller.refineState(for: model) == .downloaded {
                CatalogRowButton(title: "Upgrade") { service.startDownload() }
                    .help("A newer version of this model is available")
            } else {
                localStatus(
                    controller.refineState(for: model),
                    download: { service.startDownload() },
                    cancel: { service.cancelDownload() }
                )
            }
        }
    }

    private func ollamaRow(isSelected: Bool) -> some View {
        let isConnected = aiService.connectedProviders.contains(.ollama)
        let baseURL = UserDefaults.standard.string(forKey: "ollamaBaseURL") ?? "http://localhost:11434"
        let subtitle = isConnected
            ? "\(aiService.selectedModel(for: .ollama)) · \(Self.host(of: baseURL))"
            : String(format: String(localized: "Local server · %@"), Self.host(of: baseURL))

        return ModelCatalogRow(
            leading: .icon(.asset("provider-ollama")),
            title: "Ollama",
            subtitle: subtitle,
            isSelected: isSelected,
            onOpen: { activePanel = .ollama }
        ) {
            if aiService.isOllamaRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .help("Checking")
            } else if isConnected {
                CatalogDoneMark(label: "Connected")
            } else {
                CatalogRowButton(title: "Connect") { activePanel = .ollama }
            }
        }
    }

    private func localCLIRow(isSelected: Bool) -> some View {
        let command = aiService.localCLICommandTemplate.trimmingCharacters(in: .whitespacesAndNewlines)

        return ModelCatalogRow(
            leading: .icon(.symbol("terminal")),
            title: String(localized: "CLI Provider"),
            subtitle: command.isEmpty ? String(localized: "Claude, Codex, scripts, or any command") : command,
            isSelected: isSelected,
            onOpen: { activePanel = .localCLI }
        ) {
            if command.isEmpty {
                CatalogRowButton(title: "Set Up") { activePanel = .localCLI }
            } else {
                CatalogDoneMark(label: "Configured")
            }
        }
    }

    private func providerRow(_ descriptor: ProviderDescriptor, isSelected: Bool) -> some View {
        var capabilities: [String] = []
        if descriptor.hasTranscription { capabilities.append(String(localized: "Transcription")) }
        if descriptor.hasEnhancement { capabilities.append(String(localized: "Enhancement")) }
        if descriptor.supportsRealtime { capabilities.append(String(localized: "Real-time")) }

        return ModelCatalogRow(
            leading: .provider(descriptor),
            title: descriptor.displayName,
            subtitle: capabilities.joined(separator: " · "),
            isSelected: isSelected,
            onOpen: { activePanel = .cloudProvider(descriptor) }
        ) {
            if isConnected(descriptor) {
                CatalogDoneMark(label: "Connected")
            } else {
                CatalogRowButton(title: "Connect") {
                    activePanel = .cloudProvider(descriptor)
                }
            }
        }
    }

    @ViewBuilder
    private func localStatus(
        _ state: LocalModelInstallState,
        download: @escaping () -> Void,
        cancel: @escaping () -> Void
    ) -> some View {
        switch state {
        case .notDownloaded:
            CatalogDownloadButton(action: download)
        case .downloading(let progress, let isIndeterminate):
            CatalogDownloadingStatus(progress: progress, isIndeterminate: isIndeterminate, onCancel: cancel)
        case .optimizing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.7)
                Text("Optimizing")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(AppTheme.Text.secondary)
            }
        case .downloaded:
            CatalogDoneMark(label: "Downloaded")
        case .builtIn:
            CatalogDoneMark(label: "Built into macOS")
        case .unavailable(let reason):
            Text("Unavailable")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .help(reason)
        }
    }

    private func customMenu(onEdit: @escaping () -> Void, onDelete: @escaping () -> Void) -> some View {
        Menu {
            Button("Edit", action: onEdit)
            Button("Delete", role: .destructive, action: onDelete)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.Text.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More")
    }

    // MARK: - Footer

    private static let footerHeight: CGFloat = 34

    private var footer: some View {
        let controller = self.controller
        let installed = localModels.filter { controller.state(for: $0).isDownloaded }
        let downloadingCount =
            localModels.filter {
                if case .downloading = controller.state(for: $0) { return true }
                return false
            }.count
        let installedRefine = VoiceInkRefineModel.allCases.filter { controller.refineState(for: $0).isDownloaded }
        var segments = installed.map { model in
            (id: model.name, megabytes: controller.specs(for: model).sizeInMB ?? 0, hue: LocalModelFamily(model: model).hue)
        }
        for model in installedRefine {
            segments.append(
                (id: model.id, megabytes: LocalModelSpecs.refine(model).sizeInMB ?? 0, hue: LocalModelFamily.refine.hue))
        }
        let totalMegabytes = segments.reduce(0) { $0 + $1.megabytes }
        let downloadedCount = installed.count + installedRefine.count
        let connectedCount = ProviderDescriptor.catalog.filter(isConnected).count

        return HStack(spacing: 16) {
            HStack(spacing: 8) {
                StorageStrip(segments: segments.map { ($0.megabytes, $0.hue) })
                Text(
                    String(
                        format: String(localized: "%@ on this Mac"),
                        ByteCountFormatter.string(fromByteCount: Int64(totalMegabytes * 1_000_000), countStyle: .file)
                    ))
            }

            if downloadingCount > 0 {
                Text("\(downloadedCount) downloaded · \(downloadingCount) downloading")
            } else {
                Text("\(downloadedCount) downloaded")
            }

            Text("\(connectedCount) providers connected")

            Spacer(minLength: 0)
        }
        .font(.system(size: 11.5))
        .monospacedDigit()
        .foregroundStyle(AppTheme.Text.secondary)
        .lineLimit(1)
        .padding(.horizontal, ModelCatalogLayout.horizontalInset)
        .frame(height: Self.footerHeight)
    }

    // MARK: - Panels

    @ViewBuilder
    private var panelContent: some View {
        switch activePanel {
        case .settings:
            VStack(spacing: 0) {
                AppPanelHeader(title: "Model Settings", onClose: closePanel)
                ModelSettingsPanel()
            }
        case .localModel(let name):
            if let model = localModels.first(where: { $0.name == name }) {
                LocalModelDetailPanel(
                    subject: .transcription(model),
                    controller: controller,
                    onDelete: { confirmDeleteLocalModel(model) },
                    onClose: closePanel
                )
                .id(name)
            }
        case .refine(let model):
            LocalModelDetailPanel(
                subject: .refine(model),
                controller: controller,
                onDelete: { confirmDeleteRefine(model) },
                onClose: closePanel
            )
            .id(model.id)
        case .ollama:
            OllamaDetailPanel(onClose: closePanel)
                .environmentObject(aiService)
        case .localCLI:
            LocalCLIDetailPanel(onClose: closePanel)
                .environmentObject(aiService)
        case .cloudProvider(let descriptor):
            ProviderDetailPanel(descriptor: descriptor, onClose: closePanel)
                .environmentObject(aiService)
                .environmentObject(transcriptionModelManager)
                .id(descriptor.id)
        case .customTranscriptionModel(let model):
            CustomTranscriptionModelEditorPanel(
                editingModel: model,
                customModelManager: customModelManager,
                onClose: closePanel,
                onSave: {
                    transcriptionModelManager.refreshAllAvailableModels()
                    closePanel()
                }
            )
        case .customEnhancementModel(let provider):
            CustomEnhancementModelEditorPanel(
                editingProvider: provider,
                manager: customAIProviderManager,
                onClose: closePanel,
                onSave: closePanel
            )
        case nil:
            EmptyView()
        }
    }

    private func closePanel() {
        activePanel = nil
    }

    // MARK: - Intel warning

    private var intelMacWarningBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AppTheme.Status.warningStrong)

            Text("Local models don't work reliably on Intel Macs")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(.primary.opacity(0.85))

            Spacer()

            Button {
                selectedScope = .cloud
            } label: {
                HStack(spacing: 4) {
                    Text("Use Cloud")
                        .font(.system(size: 12, weight: .semibold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundColor(AppTheme.Status.warningStrong)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(AppTheme.Status.warningStrong.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.Status.warningStrong.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous))
    }

    // MARK: - Deletion

    private func confirmDeleteLocalModel(_ model: any TranscriptionModel) {
        let isImported = model is ImportedWhisperModel
        pendingDeletion = PendingDeletion(
            title: String(format: String(localized: "Delete %@?"), model.displayName),
            message: isImported
                ? String(localized: "This removes the imported model file from your Mac.")
                : String(localized: "This removes the model from your Mac. You can download it again anytime."),
            action: {
                if isImported, activePanel?.itemID == ModelCatalogItem.localModel(model).id {
                    activePanel = nil
                }
                let controller = self.controller
                Task { await controller.delete(model) }
            }
        )
    }

    private func confirmDeleteRefine(_ model: VoiceInkRefineModel) {
        pendingDeletion = PendingDeletion(
            title: String(format: String(localized: "Delete %@?"), model.displayName),
            message: String(localized: "This removes the model from your Mac. You can download it again anytime."),
            action: {
                Task { await VoiceInkRefineService.service(for: model).deleteModel() }
            }
        )
    }

    private func confirmDeleteCustomModel(_ model: CustomCloudModel) {
        pendingDeletion = PendingDeletion(
            title: String(localized: "Delete Custom Model"),
            message: String(
                format: String(localized: "Are you sure you want to delete the custom model '%@'?"),
                model.displayName
            ),
            action: {
                if activePanel?.itemID == ModelCatalogItem.customTranscription(model).id {
                    activePanel = nil
                }
                customModelManager.removeCustomModel(withId: model.id)
                transcriptionModelManager.refreshAllAvailableModels()
            }
        )
    }

    private func confirmDeleteCustomEnhancementModel(_ provider: CustomAIProviderConfig) {
        pendingDeletion = PendingDeletion(
            title: String(localized: "Delete Custom Enhancement Model"),
            message: String(
                format: String(localized: "Are you sure you want to delete the custom enhancement model '%@'?"),
                provider.name
            ),
            action: {
                if activePanel?.itemID == ModelCatalogItem.customEnhancement(provider).id {
                    activePanel = nil
                }
                customAIProviderManager.deleteProvider(provider)
            }
        )
    }

    // MARK: - Import

    private func presentImportPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "bin")!]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.resolvesAliases = true
        panel.title = String(localized: "Select a Whisper ggml .bin model")
        if panel.runModal() == .OK, let url = panel.url {
            Task { @MainActor in
                await whisperModelManager.importWhisperModel(from: url)
            }
        }
    }

    private static func host(of urlString: String) -> String {
        URL(string: urlString)?.host ?? urlString
    }
}

private struct StorageStrip: View {
    let segments: [(megabytes: Double, hue: Double)]

    var body: some View {
        let total = max(segments.reduce(0) { $0 + $1.megabytes }, 1)

        HStack(spacing: 1) {
            ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                Rectangle()
                    .fill(AppTheme.familyColor(hue: segment.hue))
                    .frame(width: max(2, 90 * segment.megabytes / total))
            }
        }
        .frame(width: 90, height: 5, alignment: .leading)
        .background(AppTheme.Surface.subtle)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}
