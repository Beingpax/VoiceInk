import SwiftUI
import Combine

struct AutoLearnSectionHeader: View {
    var body: some View {
        HStack(spacing: 4) {
            Text("Auto Learn")
            InfoTip(
                "VoiceInk learns from corrections you make to dictated text.",
                learnMoreURL: DocsLink.autoLearnDictionary
            )
            .accessibilityLabel("Learn about Dictionary Auto Learn")
        }
    }
}

private struct DictionaryTransferAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct DictionarySettingsPanel: View {
    @Environment(\.modelContext) private var modelContext

    let onDismiss: () -> Void
    @AppStorage(VocabularyCorrectionSettings.isEnabledKey) private var isVocabularyCorrectionEnabled = true
    @AppStorage(AutoLearnSettings.isEnabledKey) private var isAutoLearnDictionaryEnabled = true
    @AppStorage(AutoLearnSettings.minimumCorrectionsKey) private var minimumCorrections = AutoLearnSettings.defaultMinimumCorrections
    @AppStorage(AutoLearnSettings.hasFailureKey) private var hasAutoLearnFailure = false
    @AppStorage(AutoLearnSettings.failureMessageKey) private var autoLearnFailureMessage = ""
    @AppStorage(AutoLearnSettings.reviewerProviderKey) private var reviewerProvider = ""
    @AppStorage(AutoLearnSettings.reviewerModelKey) private var reviewerModel = ""
    @AppStorage(AutoLearnSettings.aiReviewModeKey) private var aiReviewMode = AutoLearnSettings.AIReviewMode.automatic
    @AppStorage(ScreenVocabularySettings.isEnabledKey) private var isScreenVocabularyEnabled = true
    @StateObject private var reviewerAIService = AIService()
    @State private var pendingReviewCount = 0
    @State private var isBackgroundReviewing = false
    @State private var isRequestingReview = false
    @State private var reviewError: String?
    @State private var reviewCompleted = false
    @State private var learnedReplacementCount: Int?
    @State private var pendingImport: DictionaryImportPayload?
    @State private var transferAlert: DictionaryTransferAlert?
    @State private var dataHealth = AutoLearnDataHealth()
    @State private var isCheckingData = false
    @State private var needsDataCheck = false
    @State private var isRepairingData = false
    @State private var showRepairConfirmation = false
    @State private var repairError: String?
    @State private var reviewerConfigurationDebounceTask: Task<Void, Never>?
    @State private var hasUnreconciledReviewerConfiguration = false

    var body: some View {
        QuickPanelScaffold {
            Form {
                Section {
                    LabeledContent("Quick Add to Dictionary") {
                        ShortcutRecorder(action: .quickAddToDictionary)
                            .controlSize(.small)
                    }
                } header: {
                    Text("Shortcut")
                }

                Section {
                    Toggle("Automatic Vocabulary Correction", isOn: $isVocabularyCorrectionEnabled)
                    // Screen names are used per recording and never saved.
                    Toggle(isOn: $isScreenVocabularyEnabled) {
                        HStack(spacing: 4) {
                            Text("Use Names on Screen")
                            InfoTip("Fixes misheard names using the names visible on screen while you record.")
                        }
                    }
                } header: {
                    HStack(spacing: 4) {
                        Text("Vocabulary")
                        InfoTip("Locally corrects words using your vocabulary and names on screen with similar spelling or sound.")
                            .accessibilityLabel("Learn about Vocabulary Correction")
                    }
                }

                Section {
                    Toggle("Auto-Learn Dictionary", isOn: $isAutoLearnDictionaryEnabled)
                        .onChange(of: isAutoLearnDictionaryEnabled) { _, isEnabled in
                            Task {
                                await AutoLearnService.shared.settingDidChange(isEnabled: isEnabled)
                                await checkAutoLearnData()
                            }
                        }

                    if isAutoLearnDictionaryEnabled {
                        aiReviewSetup
                        if !reviewerProvider.isEmpty {
                            Picker("AI review", selection: $aiReviewMode) {
                                Text("Automatic").tag(AutoLearnSettings.AIReviewMode.automatic)
                                Text("Manual").tag(AutoLearnSettings.AIReviewMode.manual)
                            }
                            pendingReviewControls
                        } else {
                            suggestionThresholdPicker
                        }
                    }

                    if dataHealth.needsRepair {
                        Label("Auto-Learn data needs repair.", appSymbol: "exclamationmark.triangle")
                        Button("Repair Auto-Learn") { showRepairConfirmation = true }
                            .disabled(isCheckingData || isRepairingData)
                        if isRepairingData {
                            ProgressView().controlSize(.small)
                                .accessibilityLabel("Repairing Auto-Learn")
                        }
                    } else if isAutoLearnDictionaryEnabled, hasAutoLearnFailure, repairError == nil {
                        Text(autoLearnFailureMessage.isEmpty
                            ? String(localized: "Auto-Learn is unavailable.") : autoLearnFailureMessage)
                            .foregroundStyle(.secondary)
                    }
                    if let repairError {
                        Text(repairError).foregroundStyle(.red)
                    }
                } header: {
                    AutoLearnSectionHeader()
                }

                Section {
                    LabeledContent("Export Dictionary") {
                        Button("Export") {
                            exportDictionary()
                        }
                    }

                    LabeledContent("Import Dictionary") {
                        Button("Import") {
                            chooseDictionaryFile()
                        }
                    }
                } header: {
                    Text("Dictionary Data")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 68, for: .scrollContent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } header: {
            panelHeader
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .task {
            await checkAutoLearnData()
            await refreshPendingReviewState()
            _ = await reviewerAIService.refreshOllamaAvailability()
        }
        .onChange(of: reviewerConfiguration) { _, _ in
            reviewError = nil
            reviewCompleted = false
            reviewerConfigurationDebounceTask?.cancel()
            hasUnreconciledReviewerConfiguration = true
            reviewerConfigurationDebounceTask = Task {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { return }
                reconcileReviewerConfiguration()
            }
        }
        .onChange(of: aiReviewMode) { _, _ in
            reviewError = nil
            reviewCompleted = false
            reviewerConfigurationDebounceTask?.cancel()
            reconcileReviewerConfiguration()
        }
        .onDisappear {
            reviewerConfigurationDebounceTask?.cancel()
            if hasUnreconciledReviewerConfiguration {
                reconcileReviewerConfiguration()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .autoLearnReviewStateChanged)
            .receive(on: RunLoop.main)) { _ in
            Task { await refreshPendingReviewState() }
        }
        .task(id: reviewerProvider) {
            if let provider = AIProvider(rawValue: reviewerProvider) {
                await refreshReviewModels(for: provider)
            }
        }
        .onChange(of: hasAutoLearnFailure) { _, failed in
            if !failed { reviewError = nil }
            Task {
                if failed { await checkAutoLearnData() }
                await refreshPendingReviewState()
            }
        }
        .onChange(of: autoLearnFailureMessage) { _, _ in
            Task { await checkAutoLearnData() }
        }
        .alert("Repair Auto-Learn?", isPresented: $showRepairConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Repair", role: .destructive) {
                Task { await repairAutoLearnData() }
            }
        } message: {
            if dataHealth.resetsDismissals {
                Text("Repair backs up damaged Auto-Learn data and resets it. Saved dictionary entries are kept. Previously dismissed suggestions may appear again.")
            } else {
                Text("Repair backs up damaged Auto-Learn data and resets it. Saved dictionary entries are kept.")
            }
        }
        .sheet(item: $pendingImport) { payload in
            DictionaryImportPreviewSheet(
                payload: payload,
                onCancel: {
                    pendingImport = nil
                },
                onImported: { _ in
                    pendingImport = nil
                }
            )
        }
        .alert(item: $transferAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .cancel(Text("OK"))
            )
        }
    }

    private var suggestionThresholdPicker: some View {
        LabeledContent {
            Picker("Suggest after", selection: Binding(
                get: { AutoLearnSettings.clampedMinimumCorrections(minimumCorrections) },
                set: { minimumCorrections = $0 }
            )) {
                Text("1 correction").tag(1)
                Text("2 corrections").tag(2)
                Text("3 corrections").tag(3)
            }
            .labelsHidden()
            .onChange(of: minimumCorrections) { _, _ in
                Task { await AutoLearnService.shared.suggestionThresholdDidChange() }
            }
        } label: {
            HStack(spacing: 4) {
                Text("Suggest after")
                InfoTip("Increase this number to show fewer suggestions. A suggestion appears only after you make the same correction this many times.")
            }
        }
    }

    private var isReviewing: Bool { isBackgroundReviewing || isRequestingReview }

    @MainActor
    @ViewBuilder
    private var pendingReviewControls: some View {
        if pendingReviewCount > 0 || isReviewing {
            LabeledContent("Pending corrections") {
                HStack {
                    Text(pendingReviewCount, format: .number)
                        .monospacedDigit()
                    if isReviewing {
                        ProgressView().controlSize(.small)
                            .accessibilityLabel("Reviewing corrections")
                    }
                    Button {
                        Task { await reviewPendingCorrections() }
                    } label: {
                        if hasAutoLearnFailure || reviewError != nil || aiReviewMode == .automatic {
                            Text("Retry")
                        } else {
                            Text("Review")
                        }
                    }
                    .disabled(isReviewing || isRepairingData || dataHealth.needsRepair)
                }
            }
        }
        if reviewCompleted {
            if let learnedReplacementCount {
                if learnedReplacementCount == 0 {
                    Label("No new replacements learned", appSymbol: "checkmark.circle")
                        .foregroundStyle(.secondary)
                } else {
                    Label {
                        Text("Learned \(learnedReplacementCount) replacements")
                    } icon: {
                        Image(appSymbol: "checkmark.circle")
                    }
                    .foregroundStyle(.secondary)
                }
            } else {
                Label("Review complete", appSymbol: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
        }
        if let reviewError, reviewError != autoLearnFailureMessage {
            Text(reviewError).foregroundStyle(.red)
        }
    }

    @MainActor
    private func refreshPendingReviewState() async {
        do {
            let state = try await AutoLearnService.shared.pendingReviewState()
            pendingReviewCount = state.count
            isBackgroundReviewing = state.isReviewing
        } catch {
            reviewError = error.localizedDescription
        }
    }

    @MainActor
    private func reviewPendingCorrections() async {
        guard !isRequestingReview else { return }
        isRequestingReview = true
        reviewCompleted = false
        reviewError = nil
        defer { isRequestingReview = false }
        do {
            let learnedCount = try await AutoLearnService.shared.reviewPendingCorrections()
            learnedReplacementCount = aiReviewMode == .manual ? learnedCount : nil
            reviewCompleted = true
        } catch is CancellationError {
            // Switching providers or disabling Auto-Learn leaves work queued.
        } catch {
            reviewError = error.localizedDescription
        }
        await refreshPendingReviewState()
    }

    @MainActor
    private func reconcileReviewerConfiguration() {
        hasUnreconciledReviewerConfiguration = false
        // Reconciliation must survive cancellation of the debounce task.
        Task {
            await AutoLearnService.shared.suggestionThresholdDidChange()
            await refreshPendingReviewState()
        }
    }

    private var reviewerConfiguration: AutoLearnSettings.ReviewerSelection {
        .init(providerName: reviewerProvider, modelName: reviewerModel)
    }

    private var reviewProviders: [AIProvider] {
        reviewerAIService.connectedProviders.filter { $0 != .voiceInkRefine }
    }

    @ViewBuilder
    private var aiReviewSetup: some View {
        Picker("AI setup", selection: reviewProviderSelection) {
            ForEach(reviewSetupOptions, id: \.self) { option in
                Text(reviewSetupTitle(option)).tag(option)
            }
        }
        if let provider = AIProvider(rawValue: reviewerProvider), provider != .voiceInkRefine {
            if provider == .localCLI {
                LabeledContent("AI Model", value: "Default")
            } else {
                EnhancementModelPicker(title: "AI Model", provider: provider,
                    models: reviewModels(for: provider),
                    savedCustomModelID: reviewerModel, draftModel: $reviewerModel)
            }
            if !reviewProviders.contains(provider) {
                Text("Connect this provider in AI Models to resume Auto-Learn review.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if provider == .openRouter || provider == .ollama {
                Button("Refresh Models") {
                    Task { await refreshReviewModels(for: provider) }
                }
            }
        } else if reviewProviders.isEmpty {
            Text("Connect a provider in AI Models to enable AI review.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func reviewSetupTitle(_ option: String) -> String {
        if option.isEmpty { return String(localized: "Local Auto-Learn") }
        if reviewProviders.contains(where: { $0.rawValue == option }) { return option }
        return String(localized: "\(option) (unavailable)")
    }

    private var reviewSetupOptions: [String] {
        var options = [""] + reviewProviders.map(\.rawValue)
        if !reviewerProvider.isEmpty, !options.contains(reviewerProvider) {
            options.append(reviewerProvider)
        }
        return options
    }

    private var reviewProviderSelection: Binding<String> {
        Binding(get: { reviewerProvider }, set: { providerName in
            reviewerModel = AIProvider(rawValue: providerName).map { defaultReviewModel(for: $0) } ?? ""
            reviewerProvider = providerName
        })
    }

    private func defaultReviewModel(for provider: AIProvider) -> String {
        let selected = reviewerAIService.selectedModel(for: provider)
        let models = reviewerAIService.availableModels(for: provider)
        if provider.supportsCustomModelID || provider == .localCLI || models.contains(selected) { return selected }
        return models.first ?? selected
    }

    @MainActor
    private func refreshReviewModels(for provider: AIProvider) async {
        switch provider {
        case .ollama: _ = await reviewerAIService.refreshOllamaAvailability()
        case .openRouter: await reviewerAIService.fetchOpenRouterModels()
        default: break
        }
    }

    private func reviewModels(for provider: AIProvider) -> [String] {
        var models = reviewerAIService.availableModels(for: provider)
        if !reviewerModel.isEmpty, !models.contains(reviewerModel) { models.append(reviewerModel) }
        return models
    }

    @MainActor
    private func checkAutoLearnData() async {
        guard !isRepairingData else { return }
        if isCheckingData {
            needsDataCheck = true
            return
        }
        isCheckingData = true
        defer { isCheckingData = false }
        repeat {
            needsDataCheck = false
            do {
                dataHealth = try await AutoLearnService.shared.checkDataHealth()
                repairError = nil
            } catch {
                dataHealth = AutoLearnDataHealth()
                repairError = error.localizedDescription
            }
        } while needsDataCheck && !Task.isCancelled
    }

    @MainActor
    private func repairAutoLearnData() async {
        guard !isRepairingData else { return }
        isRepairingData = true
        repairError = nil
        do {
            try await AutoLearnService.shared.repairData()
            isRepairingData = false
            await checkAutoLearnData()
        } catch {
            isRepairingData = false
            repairError = error.localizedDescription
        }
    }

    private var panelHeader: some View {
        HStack(spacing: 12) {
            Text("Dictionary Settings")
                .font(.headline)
                .fontWeight(.semibold)

            Spacer()

            AppIconButton(
                systemName: "xmark",
                help: "Close",
                size: 28,
                iconSize: 14,
                action: onDismiss
            )
        }
        .padding(.horizontal, 20)
        .frame(height: QuickPanelMetrics.headerHeight)
    }

    @MainActor
    private func exportDictionary() {
        do {
            let archive = try DictionaryImportExportService.makeArchive(modelContext: modelContext)
            let data = try DictionaryImportExportService.encodeArchive(archive)
            guard let url = try DictionaryFilePanelService.saveDictionaryData(data) else {
                return
            }
            showTransferAlert(
                title: String(localized: "Dictionary Exported"),
                message: String(
                    format: String(localized: "Vocabulary and word replacements were exported to %@."),
                    url.lastPathComponent
                )
            )
        } catch {
            showTransferAlert(
                title: String(localized: "Export Failed"),
                message: error.localizedDescription
            )
        }
    }

    @MainActor
    private func chooseDictionaryFile() {
        do {
            guard let data = try DictionaryFilePanelService.chooseDictionaryData() else {
                return
            }
            pendingImport = try DictionaryImportExportService.decodeArchiveData(data)
        } catch {
            showTransferAlert(
                title: String(localized: "Import Failed"),
                message: error.localizedDescription
            )
        }
    }

    private func showTransferAlert(title: String, message: String) {
        transferAlert = DictionaryTransferAlert(title: title, message: message)
    }
}
