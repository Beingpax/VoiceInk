import SwiftUI

struct CustomTranscriptionModelEditorPanel: View {
    let editingModel: CustomCloudModel?
    @ObservedObject var customModelManager: CustomCloudModelManager
    let onClose: () -> Void
    let onSave: () -> Void

    @State private var displayName = ""
    @State private var apiEndpoint = ""
    @State private var apiKey = ""
    @State private var modelName = ""
    @State private var isMultilingual = true
    @State private var validationErrors: [String] = []
    @State private var isSaving = false
    @State private var connectionTest: ConnectionTestState = .idle
    @State private var connectionTestTask: Task<Void, Never>?

    private var isEditing: Bool {
        editingModel != nil
    }

    private var canTestConnection: Bool {
        !apiEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func resetConnectionTest() {
        connectionTestTask?.cancel()
        connectionTestTask = nil
        connectionTest = .idle
    }

    private func runConnectionTest() {
        connectionTestTask?.cancel()
        connectionTest = .testing
        let endpoint = apiEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelName.trimmingCharacters(in: .whitespacesAndNewlines)

        connectionTestTask = Task {
            let result = await CustomModelConnectionTester.testTranscriptionEndpoint(
                endpoint: endpoint,
                apiKey: key,
                modelName: model
            )
            guard !Task.isCancelled else { return }
            await MainActor.run {
                connectionTest = ConnectionTestState(result: result)
            }
        }
    }

    var body: some View {
        QuickPanelScaffold {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    CustomModelEditorSection(title: "Details") {
                        VStack(spacing: 10) {
                            CustomModelTextField(
                                label: "Display Name", placeholder: String(localized: "My Custom Model"),
                                text: $displayName)
                            CustomModelTextField(
                                label: "API Endpoint", placeholder: "https://api.openai.com/v1/audio/transcriptions",
                                text: $apiEndpoint)
                            CustomModelTextField(
                                label: "API Key", placeholder: String(localized: "Paste API key"), text: $apiKey,
                                isSecure: true)
                            CustomModelTextField(
                                label: "Model Name", placeholder: "gpt-4o-mini-transcribe", text: $modelName)
                            CustomModelToggleRow(title: "Multilingual Model", isOn: $isMultilingual)
                            ConnectionTestRow(
                                state: connectionTest, isDisabled: !canTestConnection, action: runConnectionTest)
                        }
                    }

                    ConnectionTestResultBox(state: connectionTest)

                    if !validationErrors.isEmpty {
                        CustomModelErrorBox(messages: validationErrors)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 76)
                .padding(.bottom, 72)
            }
        } header: {
            editorHeader(
                title: isEditing
                    ? "Edit Custom Transcription Model" : "Add Custom Transcription Model"
            )
        } footer: {
            editorFooter(
                primaryTitle: isSaving ? "Saving" : isEditing ? "Save Changes" : "Add Model",
                isPrimaryDisabled: !canSave || isSaving,
                primaryAction: saveModel
            )
        }
        .onAppear(perform: loadModel)
        .onChange(of: editingModel?.id) { _, _ in
            loadModel()
        }
        .onChange(of: apiEndpoint) { _, _ in resetConnectionTest() }
        .onChange(of: apiKey) { _, _ in resetConnectionTest() }
        .onChange(of: modelName) { _, _ in resetConnectionTest() }
    }

    private var canSave: Bool {
        !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func loadModel() {
        if let editingModel {
            displayName = editingModel.displayName
            apiEndpoint = editingModel.apiEndpoint
            apiKey = APIKeyManager.shared.getCustomModelAPIKey(forModelId: editingModel.id) ?? ""
            modelName = editingModel.modelName
            isMultilingual = editingModel.isMultilingualModel
        } else {
            displayName = ""
            apiEndpoint = "https://api.openai.com/v1/audio/transcriptions"
            apiKey = ""
            modelName = "gpt-4o-mini-transcribe"
            isMultilingual = true
        }

        validationErrors = []
        isSaving = false
        resetConnectionTest()
    }

    private func saveModel() {
        let trimmedDisplayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEndpoint = apiEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModelName = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let generatedName = trimmedDisplayName.lowercased().replacingOccurrences(of: " ", with: "-")

        validationErrors = customModelManager.validateModelDetails(
            name: generatedName,
            displayName: trimmedDisplayName,
            apiEndpoint: trimmedEndpoint,
            modelName: trimmedModelName,
            excludingId: editingModel?.id
        )

        if trimmedKey.isEmpty {
            validationErrors.append(String(localized: "API key cannot be empty"))
        }

        guard validationErrors.isEmpty else { return }
        isSaving = true

        if let editingModel {
            let updatedModel = CustomCloudModel(
                id: editingModel.id,
                name: generatedName,
                displayName: trimmedDisplayName,
                description: "Custom transcription model",
                apiEndpoint: trimmedEndpoint,
                modelName: trimmedModelName,
                isMultilingual: isMultilingual
            )

            guard customModelManager.updateCustomModel(updatedModel, apiKey: trimmedKey) else {
                validationErrors = [String(localized: "Failed to save API key securely")]
                isSaving = false
                return
            }
        } else {
            let customModel = CustomCloudModel(
                name: generatedName,
                displayName: trimmedDisplayName,
                description: "Custom transcription model",
                apiEndpoint: trimmedEndpoint,
                modelName: trimmedModelName,
                isMultilingual: isMultilingual
            )

            guard customModelManager.addCustomModel(customModel, apiKey: trimmedKey) else {
                validationErrors = [String(localized: "Failed to save API key securely")]
                isSaving = false
                return
            }
        }

        isSaving = false
        onSave()
    }

    private func editorHeader(title: LocalizedStringKey) -> some View {
        CustomModelEditorHeader(title: title, onClose: onClose)
    }

    private func editorFooter(
        primaryTitle: LocalizedStringKey, isPrimaryDisabled: Bool, primaryAction: @escaping () -> Void
    ) -> some View {
        CustomModelEditorFooter(
            primaryTitle: primaryTitle,
            isPrimaryDisabled: isPrimaryDisabled,
            onCancel: onClose,
            onPrimary: primaryAction
        )
    }
}

struct CustomEnhancementModelEditorPanel: View {
    let editingProvider: CustomAIProviderConfig?
    @ObservedObject var manager: CustomAIProviderManager
    let onClose: () -> Void
    let onSave: () -> Void

    @State private var displayName = ""
    @State private var baseURL = ""
    @State private var apiKey = ""
    @State private var modelName = ""
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var connectionTest: ConnectionTestState = .idle
    @State private var connectionTestTask: Task<Void, Never>?
    @State private var testedBaseURL: String?

    private var isEditing: Bool {
        editingProvider != nil
    }

    private var canTestConnection: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func resetConnectionTest() {
        connectionTestTask?.cancel()
        connectionTestTask = nil
        connectionTest = .idle
        testedBaseURL = nil
    }

    private func runConnectionTest() {
        connectionTestTask?.cancel()
        connectionTest = .testing
        let url = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = modelName.trimmingCharacters(in: .whitespacesAndNewlines)

        connectionTestTask = Task {
            let test = await CustomModelConnectionTester.testEnhancementEndpoint(
                baseURL: url,
                apiKey: key,
                modelName: model
            )
            guard !Task.isCancelled else { return }
            await MainActor.run {
                // A field edited while the test ran makes its result stale.
                guard !Task.isCancelled,
                    baseURL.trimmingCharacters(in: .whitespacesAndNewlines) == url,
                    apiKey.trimmingCharacters(in: .whitespacesAndNewlines) == key,
                    modelName.trimmingCharacters(in: .whitespacesAndNewlines) == model
                else { return }

                // The test passed with `/chat/completions` added. Requests go to the saved URL
                // as it is, so the field takes the URL that works.
                if test.url != url {
                    testedBaseURL = test.url
                    baseURL = test.url
                }
                connectionTest = ConnectionTestState(result: test.result)
            }
        }
    }

    var body: some View {
        QuickPanelScaffold {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    CustomModelEditorSection(title: "Details") {
                        VStack(spacing: 10) {
                            CustomModelTextField(
                                label: "Display Name", placeholder: String(localized: "My Enhancement Model"),
                                text: $displayName)
                            CustomModelTextField(
                                label: "Base URL", placeholder: "https://api.openai.com/v1/chat/completions",
                                text: $baseURL)
                            CustomModelTextField(
                                label: "API Key", placeholder: String(localized: "Paste API key"), text: $apiKey,
                                isSecure: true)
                            CustomModelTextField(label: "Model Name", placeholder: "gpt-5.5", text: $modelName)
                            ConnectionTestRow(
                                state: connectionTest, isDisabled: !canTestConnection, action: runConnectionTest)
                        }
                    }

                    ConnectionTestResultBox(state: connectionTest)

                    if let errorMessage {
                        CustomModelErrorBox(messages: [errorMessage])
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 76)
                .padding(.bottom, 72)
            }
        } header: {
            CustomModelEditorHeader(
                title: isEditing
                    ? "Edit Custom Enhancement Model" : "Add Custom Enhancement Model",
                onClose: onClose
            )
        } footer: {
            CustomModelEditorFooter(
                primaryTitle: primaryButtonTitle,
                isPrimaryDisabled: !canSave || isSaving || connectionTest.isTesting,
                onCancel: onClose,
                onPrimary: saveProvider
            )
        }
        .onAppear(perform: loadProvider)
        .onDisappear(perform: resetConnectionTest)
        .onChange(of: editingProvider?.id) { _, _ in
            loadProvider()
        }
        .onChange(of: baseURL) { _, newValue in
            // The test's own replacement of the URL keeps its result.
            if newValue != testedBaseURL { resetConnectionTest() }
        }
        .onChange(of: apiKey) { _, _ in resetConnectionTest() }
        .onChange(of: modelName) { _, _ in resetConnectionTest() }
    }

    private var canSave: Bool {
        !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !modelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func loadProvider() {
        if let editingProvider {
            displayName = editingProvider.name
            baseURL = editingProvider.baseURL
            apiKey = APIKeyManager.shared.getCustomAIProviderAPIKey(forProviderId: editingProvider.id) ?? ""
            modelName = editingProvider.modelName
        } else {
            displayName = ""
            baseURL = "https://api.openai.com/v1/chat/completions"
            apiKey = ""
            modelName = "gpt-5.5"
        }

        errorMessage = nil
        isSaving = false
        resetConnectionTest()
    }

    private var primaryButtonTitle: LocalizedStringKey {
        if isSaving {
            return "Saving"
        }

        return isEditing ? "Save Changes" : "Add Model"
    }

    private func saveProvider() {
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedModelName = modelName.trimmingCharacters(in: .whitespacesAndNewlines)

        var validationErrors = manager.validateProvider(
            name: trimmedName,
            baseURL: trimmedURL,
            model: trimmedModelName,
            excluding: editingProvider?.id
        )

        if trimmedKey.isEmpty {
            validationErrors.append(String(localized: "API key cannot be empty"))
        }

        guard validationErrors.isEmpty else {
            errorMessage = validationErrors.joined(separator: "\n")
            return
        }

        errorMessage = nil

        let provider = CustomAIProviderConfig(
            id: editingProvider?.id ?? UUID(),
            name: trimmedName,
            baseURL: trimmedURL,
            models: [trimmedModelName],
            selectedModel: trimmedModelName
        )

        if isEditing {
            isSaving = true
            let didSave = manager.updateProvider(provider, apiKey: trimmedKey)
            isSaving = false

            if didSave {
                onSave()
            } else {
                errorMessage = String(localized: "Failed to save custom enhancement model")
            }
            return
        }

        isSaving = true
        let didSave = manager.addProvider(provider, apiKey: trimmedKey)
        isSaving = false

        if didSave {
            onSave()
        } else {
            errorMessage = String(localized: "Failed to save API key securely")
        }
    }
}

private enum CustomModelEditorMetrics {
    static let labelWidth: CGFloat = 112
    static let fieldMaxWidth: CGFloat = 220
}

private struct CustomModelEditorSection<Content: View>: View {
    let title: LocalizedStringKey
    let content: () -> Content

    init(title: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ModelPanelSectionTitle(title: title)

            VStack(spacing: 0) {
                content()
            }
            .padding(12)
            .background(AppCardBackground())
        }
    }
}

private struct CustomModelTextField: View {
    let label: LocalizedStringKey
    let placeholder: String
    @Binding var text: String
    var isSecure = false

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(width: CustomModelEditorMetrics.labelWidth, alignment: .leading)

            Group {
                if isSecure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField("", text: $text, prompt: Text(verbatim: placeholder))
                }
            }
            .appTextField()
            .font(.callout)
            .frame(maxWidth: CustomModelEditorMetrics.fieldMaxWidth, alignment: .trailing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private enum ConnectionTestState: Equatable {
    case idle
    case testing
    case success
    case failure(message: String)

    init(result: ConnectionTestResult) {
        switch result {
        case .success:
            self = .success
        case .failure(let message):
            self = .failure(message: message)
        }
    }

    var isTesting: Bool {
        self == .testing
    }
}

private struct ConnectionTestRow: View {
    let state: ConnectionTestState
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("Connection")
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(width: CustomModelEditorMetrics.labelWidth, alignment: .leading)

            Button(action: action) {
                Text("Test")
                    .font(.callout.weight(.medium))
            }
            .glassSecondaryButton()
            .disabled(isDisabled || state.isTesting)

            inlineStatus

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var inlineStatus: some View {
        switch state {
        case .idle, .failure:
            EmptyView()
        case .testing:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                Text("Testing…")
            }
            .font(.callout)
            .foregroundStyle(AppTheme.Text.secondary)
        case .success:
            Label("Test successful", systemImage: "checkmark.circle")
                .font(.callout)
                .foregroundStyle(AppTheme.Status.positive)
                .lineLimit(1)
        }
    }
}

private struct ConnectionTestResultBox: View {
    let state: ConnectionTestState

    @ViewBuilder
    var body: some View {
        switch state {
        case .idle, .testing, .success:
            EmptyView()
        case .failure(let message):
            CustomModelErrorBox(messages: [message])
        }
    }
}

private struct CustomModelToggleRow: View {
    let title: LocalizedStringKey
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary)
                .frame(width: CustomModelEditorMetrics.labelWidth, alignment: .leading)

            SettingsSwitch(isOn: $isOn)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CustomModelErrorBox: View {
    let messages: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(messages, id: \.self) { message in
                Text(message)
                    .font(.caption)
                    .foregroundStyle(AppTheme.Status.error)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(AppCardBackground())
    }
}

private struct CustomModelEditorHeader: View {
    let title: LocalizedStringKey
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundColor(AppTheme.Text.primary)

                InfoTip(
                    "Connect a service that isn't in VoiceInk's list. It must use the same request format as OpenAI's API.",
                    learnMoreURL: DocsLink.customModels
                )
            }

            Spacer()

            GlassCloseButton(action: onClose)
        }
        .padding(.horizontal, 20)
        .frame(height: QuickPanelMetrics.headerHeight)
    }
}

private struct CustomModelEditorFooter: View {
    let primaryTitle: LocalizedStringKey
    let isPrimaryDisabled: Bool
    let onCancel: () -> Void
    let onPrimary: () -> Void

    var body: some View {
        // Cancel and the primary action sit together on the trailing edge, as one glass group.
        CatalogGlassGroup {
            HStack(spacing: 10) {
                Button(action: onCancel) {
                    Text("Cancel")
                        .padding(.horizontal, 4)
                }
                .glassSecondaryButton(.large)
                .keyboardShortcut(.cancelAction)

                Button(action: onPrimary) {
                    Text(primaryTitle)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 4)
                }
                .glassPrimaryButton(.large)
                .disabled(isPrimaryDisabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 20)
        .frame(height: QuickPanelMetrics.footerHeight)
    }
}
