import SwiftUI

struct ModeConfigFormView: View {
    let mode: ConfigurationMode
    let modeManager: ModeManager
    @Binding var draft: ModeConfigDraft
    @Binding var validationErrors: [ModeValidationError]
    @Binding var showValidationAlert: Bool
    let onDismiss: () -> Void
    let onSave: () -> Void
    let onDelete: () -> ModeRemovalResult
    let openPromptEditor: (PromptEditorView.Mode) -> Void

    @EnvironmentObject private var aiService: AIService
    @EnvironmentObject private var modeWarmupStore: ModeFormWarmupStore
    @FocusState private var isNameFieldFocused: Bool

    @State private var isShowingIconPicker = false
    @State private var isShowingDeleteConfirmation = false
    @State private var isShowingDefaultModeDeleteAlert = false
    @State private var pendingTranscriptionModelSwitch: PendingTranscriptionModelSwitch?

    private struct PendingTranscriptionModelSwitch {
        let selectionKey: String
        let languageChange: TranscriptionLanguageChange
    }

    private struct ModelMenuGroup {
        let title: String
        var models: [any TranscriptionModel]
    }

    private var isDeletingDefaultMode: Bool {
        modeManager.getConfiguration(with: draft.id)?.isDefault == true
    }

    private var effectiveModelName: String? {
        draft.selectedTranscriptionModelName
    }

    private var warmupSnapshot: ModeFormWarmupSnapshot {
        modeWarmupStore.snapshot
    }

    private var selectedTranscriptionModel: (any TranscriptionModel)? {
        warmupSnapshot.transcriptionModel(named: effectiveModelName)
    }

    private var selectedPrompt: CustomPrompt? {
        guard let selectedPromptId = draft.selectedPromptId else { return nil }
        return warmupSnapshot.prompts.first { $0.id == selectedPromptId }
    }

    private var aiProviderOptions: [AIProvider] {
        warmupSnapshot.connectedAIProviders.filter { $0 != .codex } + [.codex]
    }

    private var configuredSelectedAIProvider: AIProvider? {
        let selectedProvider: AIProvider?
        if let providerName = draft.selectedAIProvider {
            selectedProvider = AIProvider(rawValue: providerName)
        } else {
            selectedProvider = aiProviderOptions.first { $0 != .codex }
        }

        guard let selectedProvider,
            selectedProvider.supportsEnhancement,
            aiProviderOptions.contains(selectedProvider)
        else { return nil }

        return selectedProvider
    }

    var body: some View {
        QuickPanelScaffold(inheritsContentBackground: true) {
            formContent
        } header: {
            header
        } footer: {
            footer
        }
        .onAppear {
            applyVoiceInkRefineRulesIfNeeded()
            applyOutputRules()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isNameFieldFocused = true
            }
        }
        .onChange(of: draft.isAIEnhancementEnabled) { _, _ in
            applyOutputRules()
        }
        .onChange(of: draft.selectedPromptId) { _, _ in
            applyOutputRules()
        }
        .onChange(of: draft.selectedAIProvider) { _, _ in
            applyOutputRules()
        }
        .onChange(of: draft.selectedAIModel) { _, _ in
            applyOutputRules()
        }
    }

    private var header: some View {
        AppWindowToolbar(showsNavigationControls: false) {
            AppIconButton(systemName: "chevron.left", help: "Back to modes", action: onDismiss)

            Button {
                isShowingIconPicker.toggle()
            } label: {
                ModeIconView(icon: draft.icon, size: draft.icon.kind == .emoji ? 22 : 18)
                    .frame(width: 36, height: 36)
                    .background(
                        AppCardBackground(isSelected: false, cornerRadius: 18)
                    )
            }
            .buttonStyle(.plain)
            .popover(isPresented: $isShowingIconPicker, arrowEdge: .bottom) {
                ModeIconPickerView(
                    selectedIcon: $draft.icon,
                    isPresented: $isShowingIconPicker
                )
            }

            TextField("Mode name", text: $draft.name)
                .textFieldStyle(.plain)
                .font(.system(size: 16, weight: .semibold))
                .focused($isNameFieldFocused)

            Spacer()
        }
    }

    private var formContent: some View {
        Form {
            ModeTriggerSection(
                appConfigs: $draft.appConfigs,
                websiteConfigs: $draft.websiteConfigs,
                triggerGroups: $draft.triggerGroups,
                triggerWords: $draft.triggerWords,
                modeId: draft.id,
                cleanURL: modeManager.cleanURL
            )
            transcriptionSection
            aiEnhancementSection
            advancedSection
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 68, for: .scrollContent)
        .contentMargins(.bottom, 58, for: .scrollContent)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog(
            "Delete Mode?",
            isPresented: $isShowingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            if case .edit = mode {
                Button("Delete", role: .destructive) {
                    if case .blockedDefault = onDelete() {
                        isShowingDefaultModeDeleteAlert = true
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                String(
                    format: String(localized: "Are you sure you want to delete '%@'? This action cannot be undone."),
                    modeManager.getConfiguration(with: draft.id)?.name ?? draft.name))
        }
        .alert(
            "Default Mode Can’t Be Deleted",
            isPresented: $isShowingDefaultModeDeleteAlert,
            actions: {
                Button("OK", role: .cancel) {}
            },
            message: {
                Text(
                    String(
                        format: String(
                            localized: "'%@' is the default mode. Set another mode as default before deleting it."
                        ),
                        draft.name
                    )
                )
            }
        )
        .modeValidationAlert(errors: validationErrors, isPresented: $showValidationAlert)
    }

    private var transcriptionSection: some View {
        Section("Transcription") {
            if warmupSnapshot.usableTranscriptionModels.isEmpty {
                Text(
                    "No transcription models available. Please connect to a cloud service or download a local model in the AI Models tab."
                )
                .foregroundColor(.secondary)
            } else {
                let availableModels = warmupSnapshot.usableTranscriptionModels
                let openRouterModels = availableModels.filter { $0.provider == .openRouter }
                let recommendations = ModelRecommendations(languages: draft.transcriptionLanguages)
                let recommendedModels = availableModels.filter { recommendations.rank(of: $0) != nil }
                    .sorted { (recommendations.rank(of: $0) ?? 0) < (recommendations.rank(of: $1) ?? 0) }
                let otherModelGroups = Self.modelMenuGroups(
                    availableModels.filter { $0.provider != .openRouter && recommendations.rank(of: $0) == nil }
                )

                LabeledContent("Model") {
                    Menu {
                        if !recommendedModels.isEmpty {
                            Section(
                                String(
                                    format: String(localized: "Suggested for %@"), recommendations.languageDescription)
                            ) {
                                ForEach(recommendedModels, id: \.selectionKey) { model in
                                    transcriptionModelMenuItem(model, role: recommendations.role(for: model))
                                }
                            }
                        }

                        ForEach(otherModelGroups, id: \.title) { group in
                            Section(group.title) {
                                ForEach(group.models, id: \.selectionKey) { model in
                                    transcriptionModelMenuItem(model)
                                }
                            }
                        }

                        if !openRouterModels.isEmpty {
                            Menu("OpenRouter") {
                                ForEach(openRouterModels, id: \.selectionKey) { model in
                                    transcriptionModelMenuItem(model)
                                }
                            }
                        }
                    } label: {
                        // Resolves removed models to their replacement.
                        Text(
                            selectedTranscriptionModel
                                .flatMap { model in availableModels.first { $0.selectionKey == model.selectionKey } }
                                .map(\.displayName)
                                ?? String(localized: "Unavailable")
                        )
                            .lineLimit(1)
                    }
                    .menuStyle(.borderlessButton)
                }
                .confirmationDialog(
                    pendingTranscriptionModelSwitch?.languageChange.title ?? "",
                    isPresented: Binding(
                        get: { pendingTranscriptionModelSwitch != nil },
                        set: { if !$0 { pendingTranscriptionModelSwitch = nil } }
                    ),
                    titleVisibility: .visible,
                    presenting: pendingTranscriptionModelSwitch
                ) { pendingSwitch in
                    Button("Switch Model") {
                        draft.selectedTranscriptionModelName = pendingSwitch.selectionKey
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { pendingSwitch in
                    Text(pendingSwitch.languageChange.message)
                }
                .onChange(of: draft.selectedTranscriptionModelName) { _, newModelName in
                    if let modelName = newModelName,
                        let model = warmupSnapshot.transcriptionModel(named: modelName)
                    {
                        draft.isRealtimeTranscriptionEnabled = TranscriptionRealtimeSupport.isAvailable(for: model)
                        draft.useCompatibleLanguage(for: model)
                    }
                }

                realtimeToggle
            }

            languagePicker

            zoomTextPolishingRow

            ExpandableSettingsRow(
                title: "Transcription Formatting",
                isExpanded: $draft.isTranscriptionFormattingExpanded
            ) {
                Toggle("Smart cleanup", isOn: $draft.editing.smart)
                    .help("Remove common hesitation sounds and repeated function words locally in English and Spanish.")
                TextField("Correction cue", text: $draft.editing.correctionCue, prompt: Text("e.g. rectifico"))
                    .help("Use this phrase for AI corrections or to revise a weekday or number in Smart cleanup.")
                Toggle("Spoken code", isOn: $draft.editing.code)
                    .help("Format spoken identifiers, flags and paths, such as user underscore id and src barra main punto swift.")
                Toggle(isOn: $draft.isTextFormattingEnabled) {
                    HStack(spacing: 4) {
                        Text("Paragraph breaks")
                        InfoTip("Apply intelligent text formatting to break large block of text into paragraphs.")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func transcriptionModelMenuItem(
        _ model: any TranscriptionModel, role: ModelRecommendationRole? = nil
    ) -> some View {
        let title = role.map { String(format: String(localized: "%1$@ (%2$@)"), model.displayName, $0.title) }
            ?? model.displayName
        Button {
            selectTranscriptionModel(model)
        } label: {
            if selectedTranscriptionModel?.selectionKey == model.selectionKey {
                Label(title, appSymbol: "checkmark")
            } else {
                Text(title)
            }
        }
    }

    @ViewBuilder
    private var zoomTextPolishingRow: some View {
        if let model = selectedTranscriptionModel,
            model.name == ZoomScribeProvider.proModelName
        {
            let isEnglish = effectiveLanguage(for: model) == "en"
            let polishingBinding = Binding<Bool>(
                get: { draft.zoomTextPolishingEnabled && isEnglish },
                set: { draft.zoomTextPolishingEnabled = $0 }
            )

            Toggle("Zoom Polishing", isOn: polishingBinding)
                .disabled(!isEnglish)

            Text("Zoom's built-in polishing for Zoom Scribe transcripts, provided by Zoom AI Services. Add-on feature: Zoom may charge extra. See zoom.ai for details. English only.")
                .font(.caption)
                .foregroundStyle(.secondary)

            if !isEnglish {
                Text("Requires English. Set Language to English to use Zoom Polishing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func selectTranscriptionModel(_ model: any TranscriptionModel) {
        if let languageChange = draft.selectTranscriptionModel(model) {
            pendingTranscriptionModelSwitch = PendingTranscriptionModelSwitch(
                selectionKey: model.selectionKey, languageChange: languageChange)
        }
    }

    @ViewBuilder
    private var realtimeToggle: some View {
        if let model = selectedTranscriptionModel,
            TranscriptionRealtimeSupport.isAvailable(for: model)
        {
            Toggle("Real-time", isOn: $draft.isRealtimeTranscriptionEnabled)
                .disabled(TranscriptionRealtimeSupport.isRequired(for: model))
                .onAppear {
                    if TranscriptionRealtimeSupport.isRequired(for: model) {
                        draft.isRealtimeTranscriptionEnabled = true
                    }
                }
                .onChange(of: draft.isRealtimeTranscriptionEnabled) { _, _ in
                    draft.useCompatibleLanguage(for: model)
                }
        }
    }

    @ViewBuilder
    private var languagePicker: some View {
        if let selectedModel = effectiveModelName,
            let modelInfo = warmupSnapshot.transcriptionModel(named: selectedModel),
            modelInfo.supportedLanguages.count > 1
        {
            let languageBinding = Binding<[String]>(
                get: { TranscriptionLanguageSupport.validLanguagesOrFallback(draft.transcriptionLanguages, for: modelInfo) },
                set: { draft.setTranscriptionLanguages($0) }
            )

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("Language")
                }

                Spacer(minLength: 12)

                if modelInfo.provider == .nativeApple {
                    NativeAppleLanguageAssetControl(
                        localeIdentifier: effectiveLanguage(for: modelInfo),
                        isVisible: true,
                        startsDownloadAutomatically: true
                    )
                    .layoutPriority(1)
                    .frame(width: 28, height: 24)
                }

                TranscriptionLanguagePicker(selection: languageBinding, model: modelInfo)
            }
            .onAppear {
                draft.useCompatibleLanguage(for: modelInfo)
            }

            if TranscriptionLanguageSupport.supportsMultipleSelection(for: modelInfo) {
                Text("Choose languages to guide Whisper with their prompts. With multiple languages, Whisper detects the language automatically and may recognize other languages.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else if let selectedModel = effectiveModelName,
            let modelInfo = warmupSnapshot.transcriptionModel(named: selectedModel)
        {
            EmptyView()
                .onAppear {
                    draft.useCompatibleLanguage(for: modelInfo)
                }
        }
    }

    private var aiEnhancementSection: some View {
        Section {
            Toggle("AI Enhancement", isOn: $draft.isAIEnhancementEnabled)
                .onChange(of: draft.isAIEnhancementEnabled) { _, newValue in
                    if newValue {
                        if configuredSelectedAIProvider == nil {
                            draft.selectedAIProvider = aiProviderOptions.first { $0 != .codex }?.rawValue
                            draft.selectedAIModel = nil
                        }
                        if draft.selectedAIModel == nil,
                            let provider = configuredSelectedAIProvider,
                            provider != .localCLI, provider != .codex
                        {
                            draft.selectedAIModel = warmupSnapshot.selectedModel(for: provider)
                        }
                        if configuredSelectedAIProvider != .voiceInkRefine,
                            draft.selectedPromptId == nil
                        {
                            draft.selectedPromptId = warmupSnapshot.firstPromptId
                        }
                        if configuredSelectedAIProvider == .ollama {
                            aiService.refreshOllamaAvailabilityInBackground()
                        }
                    }
                }

            let providerBinding = Binding<AIProvider?>(
                get: {
                    configuredSelectedAIProvider
                },
                set: { newValue in
                    draft.selectedAIProvider = newValue?.rawValue
                    draft.selectedAIModel = nil
                }
            )

            if draft.isAIEnhancementEnabled {
                Group {
                    Picker("AI Provider", selection: providerBinding) {
                        if configuredSelectedAIProvider == nil { Text("Select a provider").tag(nil as AIProvider?) }
                        ForEach(aiProviderOptions, id: \.self) { provider in
                            Text(provider.rawValue).tag(Optional(provider))
                        }
                    }
                    .onChange(of: draft.selectedAIProvider) { _, newValue in
                        if let provider = newValue.flatMap({ AIProvider(rawValue: $0) }) {
                            switch provider {
                            case .codex:
                                draft.selectInitialCodexModel(available: aiService.availableModels(for: .codex),
                                                               preferred: aiService.selectedModel(for: .codex))
                            case .localCLI:
                                draft.selectedAIModel = nil
                            case .voiceInkRefine:
                                applyVoiceInkRefineRules()
                            case .ollama:
                                if draft.selectedAIModel == nil || draft.selectedAIModel?.isEmpty == true {
                                    draft.selectedAIModel = warmupSnapshot.selectedModel(for: provider)
                                }
                                aiService.refreshOllamaAvailabilityInBackground()
                            default:
                                draft.selectedAIModel = warmupSnapshot.selectedModel(for: provider)
                            }

                            if provider != .voiceInkRefine,
                                draft.selectedPromptId == nil
                            {
                                draft.selectedPromptId = warmupSnapshot.firstPromptId
                            }
                        }
                    }
                }

                if let provider = configuredSelectedAIProvider {
                    if provider == .codex {
                        Text("Codex sends dictations and enabled context to OpenAI. Configure reasoning and Fast in Models.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Refresh Codex Models") { Task { await aiService.refreshCodex() } }
                            .disabled(aiService.checkingCodex)
                            .task {
                                if aiService.codexModels.isEmpty { await aiService.refreshCodex() }
                            }
                            .onChange(of: aiService.codexModels, initial: true) { _, models in
                                draft.selectInitialCodexModel(available: models.map(\.name),
                                                             preferred: aiService.selectedModel(for: .codex))
                            }
                        if let error = aiService.codexError { Text(error).foregroundStyle(.secondary) }
                    }
                    aiModelPicker(for: provider)
                    if provider != .voiceInkRefine {
                        promptPicker
                        Toggle("Text around cursor", isOn: $draft.editing.cursorContext)
                            .help("Share up to 160 UTF-16 units on each side with the selected AI provider in supported fields. Requires a pinned target.")
                    }
                }
            }
        } header: {
            HStack(spacing: 4) {
                Text("AI Enhancement")
                InfoTip(
                    "Choose the AI provider, model, and prompt that rewrite your transcript in this mode.",
                    learnMoreURL: DocsLink.modeAIEnhancement
                )
            }
        }
    }

    @ViewBuilder
    private func aiModelPicker(for provider: AIProvider) -> some View {
        if provider == .localCLI {
            LabeledContent("AI Model") {
                Text("Default")
                    .foregroundColor(.secondary)
            }
            .onAppear {
                draft.selectedAIModel = nil
            }
        } else if provider == .voiceInkRefine {
            let models = VoiceInkRefineService.availableModelNames
            Group {
                if models.count > 1 {
                    Picker(
                        "AI Model",
                        selection: Binding(
                            get: { VoiceInkRefineService.resolvedModelName(draft.selectedAIModel) },
                            set: { draft.selectedAIModel = $0 }
                        )
                    ) {
                        ForEach(models, id: \.self) { model in
                            Text(verbatim: model).tag(model)
                        }
                    }
                } else {
                    LabeledContent("AI Model") {
                        Text(verbatim: VoiceInkRefineService.resolvedModelName(draft.selectedAIModel))
                            .foregroundColor(.secondary)
                    }
                }
            }
            .onAppear {
                applyVoiceInkRefineRules()
            }
        } else {
            let models = aiModelOptions(for: provider)
            if models.isEmpty {
                LabeledContent("AI Model") {
                    Text(
                        provider == .openRouter
                            ? LocalizedStringKey("No models loaded") : LocalizedStringKey("No models available")
                    )
                    .foregroundColor(.secondary)
                    .italic()
                }
            } else {
                let modelBinding = Binding<String>(
                    get: {
                        if let model = draft.selectedAIModel, !model.isEmpty { return model }
                        return warmupSnapshot.selectedModel(for: provider)
                    },
                    set: { newModelValue in
                        draft.selectedAIModel = newModelValue
                    }
                )

                if provider.supportsCustomModelID {
                    EnhancementModelPicker(
                        title: "AI Model",
                        provider: provider,
                        models: models,
                        savedCustomModelID: aiService.customModelID(for: provider),
                        draftModel: modelBinding
                    )
                } else {
                    Picker("AI Model", selection: modelBinding) {
                        ForEach(models, id: \.self) { model in
                            if provider == .codex && !aiService.availableModels(for: .codex).contains(model) {
                                Text("Unavailable — \(model)").tag(model)
                            } else {
                                Text(model).tag(model)
                            }
                        }
                    }
                }

                if provider == .openRouter {
                    Button("Refresh Models") {
                        Task { await aiService.fetchOpenRouterModels() }
                    }
                    .help("Refresh models")
                }
            }
        }
    }

    private func aiModelOptions(for provider: AIProvider) -> [String] {
        var models = provider == .codex ? aiService.availableModels(for: provider) : warmupSnapshot.availableModels(for: provider)

        if let selectedModel = draft.selectedAIModel,
            !selectedModel.isEmpty,
            !models.contains(selectedModel),
            !provider.supportsCustomModelID
        {
            models.insert(selectedModel, at: 0)
        }

        return models
    }

    private var promptPicker: some View {
        HStack(spacing: 8) {
            Text("Prompt")

            Spacer(minLength: 12)

            if warmupSnapshot.prompts.isEmpty {
                Text("No prompts available")
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            } else {
                Picker("", selection: $draft.selectedPromptId) {
                    ForEach(warmupSnapshot.prompts) { prompt in
                        Text(prompt.title)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .tag(prompt.id as UUID?)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }

            if let selectedPrompt {
                Button {
                    openPromptEditor(.edit(selectedPrompt))
                } label: {
                    Image(appSymbol: "pencil.circle.fill")
                        .font(.system(size: 18))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Edit this prompt and its context")
            }

            AddIconButton(helpText: "Add prompt") {
                openPromptEditor(.add)
            }
        }
    }

    private var outputChoices: [ModeOutputMode] {
        ModeOutputMode.choices(canRespond: canRespond)
    }

    private var canRespond: Bool {
        draft.isAIEnhancementEnabled
            && selectedPrompt != nil
            && configuredSelectedAIProvider != nil
            && configuredSelectedAIProvider != .voiceInkRefine
    }

    private func applyOutputRules() {
        draft.applyOutputRules(canRespond: canRespond)
    }

    private func applyVoiceInkRefineRulesIfNeeded() {
        guard configuredSelectedAIProvider == .voiceInkRefine else { return }
        applyVoiceInkRefineRules()
    }

    private func applyVoiceInkRefineRules() {
        draft.selectedAIModel = VoiceInkRefineService.resolvedModelName(draft.selectedAIModel)
        applyOutputRules()
    }

    private var advancedSection: some View {
        Section("Advanced") {
            Picker("Output", selection: $draft.outputMode) {
                ForEach(outputChoices, id: \.self) { outputMode in
                    Label(outputMode.displayName, appSymbol: outputMode.iconName)
                        .tag(outputMode)
                }
            }
            .onChange(of: draft.outputMode) { _, _ in
                applyOutputRules()
            }

            if draft.outputMode != .respond {
                Toggle(isOn: $draft.isDefault) {
                    HStack(spacing: 6) {
                        Text("Set as default")
                        InfoTip("Default mode is used when no specific app or website matches are found.")
                    }
                }
            }

            if draft.outputMode == .paste {
                Picker(selection: $draft.autoSendKey) {
                    ForEach(FinishAndSendKey.allCases, id: \.self) { key in
                        Text(key.displayName).tag(key)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("Auto Send")
                        InfoTip(
                            "Automatically presses a key combination after pasting text. Useful for chat applications or forms that use different send shortcuts."
                        )
                    }
                }
            }

            if draft.outputMode == .customCommand {
                customCommandControls
            }
        }
    }

    private var customCommandControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Command")
                InfoTip(
                    LocalizedStringKey(
                        "Runs locally with your user permissions. The final transcript is sent on stdin and exposed as VOICEINK_TRANSCRIPT."
                    ),
                    learnMoreURL: DocsLink.customCommands
                )
                Spacer()
                Menu {
                    ForEach(CustomCommandTemplate.allCases) { template in
                        Button(template.displayName) {
                            draft.customCommand = template.command
                        }
                    }
                } label: {
                    Label("Template", appSymbol: "doc.on.doc")
                }
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            TextEditor(text: $draft.customCommand)
                .font(.system(size: 12, design: .monospaced))
                .frame(minHeight: 96)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(AppTheme.Surface.control)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(AppTheme.Border.control.opacity(0.4), lineWidth: 1)
                )

        }
    }

    private var footer: some View {
        HStack {
            if case .edit = mode {
                AppActionButton("Delete", kind: .destructive) {
                    if isDeletingDefaultMode {
                        isShowingDefaultModeDeleteAlert = true
                    } else {
                        isShowingDeleteConfirmation = true
                    }
                }
            } else {
                AppActionButton("Cancel") { onDismiss() }
                    .keyboardShortcut(.escape, modifiers: [])
            }

            Spacer()

            AppActionButton("Save Changes", kind: .primary, minWidth: 100) {
                onSave()
            }
            .disabled(!draft.canSave)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(.horizontal, 20)
        .frame(height: QuickPanelMetrics.footerHeight)
    }

    private func effectiveLanguage(for model: any TranscriptionModel) -> String {
        TranscriptionLanguageSupport.validLanguagesOrFallback(draft.transcriptionLanguages, for: model).first ?? "en"
    }

    // Model menu order: local, cloud providers, then custom; OpenRouter has its own submenu.
    private static func modelMenuGroups(_ models: [any TranscriptionModel]) -> [ModelMenuGroup] {
        var groups: [ModelMenuGroup] = []
        for rank in 0...2 {
            for model in models where pickerGroupRank(model.provider) == rank {
                let title = pickerSection(model.provider)
                if let index = groups.firstIndex(where: { $0.title == title }) {
                    groups[index].models.append(model)
                } else {
                    groups.append(ModelMenuGroup(title: title, models: [model]))
                }
            }
        }
        return groups
    }

    private static func pickerGroupRank(_ provider: ModelProvider) -> Int {
        switch provider {
        case .whisper, .fluidAudio, .transcribeCpp, .nativeApple: return 0
        case .custom: return 2
        case .openRouter: return 3
        default: return 1
        }
    }

    private static func pickerSection(_ provider: ModelProvider) -> String {
        switch provider {
        case .whisper, .fluidAudio, .transcribeCpp, .nativeApple: return String(localized: "Local")
        case .custom: return String(localized: "Custom")
        default: return provider.rawValue
        }
    }

}
