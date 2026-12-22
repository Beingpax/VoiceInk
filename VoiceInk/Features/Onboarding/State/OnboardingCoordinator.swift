import SwiftUI

@MainActor
final class OnboardingCoordinator: ObservableObject {
    @Published var storedStage: String {
        didSet {
            defaults.set(storedStage, forKey: OnboardingStorageKeys.stage)
        }
    }

    @Published var storedActivePermission: String {
        didSet {
            defaults.set(storedActivePermission, forKey: OnboardingStorageKeys.activePermission)
        }
    }

    @Published var hasRequestedScreenRecording: Bool {
        didSet {
            defaults.set(hasRequestedScreenRecording, forKey: OnboardingStorageKeys.requestedScreenRecording)
        }
    }

    @Published var experienceStepIndex: Int {
        didSet {
            defaults.set(experienceStepIndex, forKey: OnboardingStorageKeys.experienceIndex)
        }
    }

    @Published var storedOnboardingAIProvider: String {
        didSet {
            defaults.set(storedOnboardingAIProvider, forKey: OnboardingStorageKeys.aiProvider)
        }
    }

    @Published var storedTranscriptionSetupKind: String {
        didSet {
            defaults.set(storedTranscriptionSetupKind, forKey: OnboardingStorageKeys.transcriptionSetupKind)
        }
    }

    @Published var storedOnboardingTranscriptionProvider: String {
        didSet {
            defaults.set(storedOnboardingTranscriptionProvider, forKey: OnboardingStorageKeys.transcriptionProvider)
        }
    }

    @Published var hasSkippedAPISetup: Bool {
        didSet {
            defaults.set(hasSkippedAPISetup, forKey: OnboardingStorageKeys.skippedAPISetup)
        }
    }

    @Published var hasSkippedModelSetup: Bool {
        didSet {
            defaults.set(hasSkippedModelSetup, forKey: OnboardingStorageKeys.skippedModelSetup)
        }
    }

    @Published var permissionStatuses: [OnboardingPermissionKind: OnboardingPermissionStatus] = [:]
    @Published var isSelectedTranscriptionProviderVerified = false
    @Published var isSelectedAPIProviderVerified = false
    @Published var isShowingSkipAPISetupWarning = false
    @Published var hasExperienceModeShortcut = false
    @Published var isExperienceModeInstalled = false
    @Published var experienceTextByKind: [OnboardingExperienceKind: String] = [:]
    @Published var isExperienceInIntroPhase = true
    @Published var clearedExperienceShortcutActions: Set<ShortcutAction> = []

    let defaults: UserDefaults
    let preservesConfiguredModes: Bool
    let permissionMonitor: PermissionMonitor
    lazy var flow = OnboardingFlowController(coordinator: self)
    lazy var permissions = OnboardingPermissionController(coordinator: self)

    init(
        defaults: UserDefaults = .standard, preservesConfiguredModes: Bool = false,
        permissionMonitor: PermissionMonitor? = nil
    ) {
        self.defaults = defaults
        self.preservesConfiguredModes = preservesConfiguredModes
        self.permissionMonitor = permissionMonitor ?? .shared
        self.storedStage = defaults.string(forKey: OnboardingStorageKeys.stage) ?? OnboardingStage.permissions.rawValue
        self.storedActivePermission =
            defaults.string(forKey: OnboardingStorageKeys.activePermission)
            ?? OnboardingPermissionKind.microphone.rawValue
        self.hasRequestedScreenRecording = defaults.bool(forKey: OnboardingStorageKeys.requestedScreenRecording)
        self.experienceStepIndex = defaults.integer(forKey: OnboardingStorageKeys.experienceIndex)
        self.storedOnboardingAIProvider =
            defaults.string(forKey: OnboardingStorageKeys.aiProvider) ?? AIProvider.groq.rawValue
        self.storedTranscriptionSetupKind =
            defaults.string(
                forKey: OnboardingStorageKeys.transcriptionSetupKind
            ) ?? OnboardingTranscriptionSetupKind.local.rawValue
        self.storedOnboardingTranscriptionProvider =
            defaults.string(
                forKey: OnboardingStorageKeys.transcriptionProvider
            ) ?? ""
        self.hasSkippedAPISetup = defaults.bool(forKey: OnboardingStorageKeys.skippedAPISetup)
        self.hasSkippedModelSetup = defaults.bool(forKey: OnboardingStorageKeys.skippedModelSetup)
    }

    var stage: OnboardingStage {
        // Resume older onboarding sessions at the final, account-free step.
        if storedStage == "license" {
            return .trust
        }

        if let stage = OnboardingStage(rawValue: storedStage) {
            return stage
        }

        if storedStage == "starterMode" || storedStage == "shortcut" {
            return .experience
        }

        return storedStage == "parakeet" ? .model : .permissions
    }

    var activePermission: OnboardingPermissionKind {
        OnboardingPermissionKind(rawValue: storedActivePermission) ?? .microphone
    }

    var requiredPermissionsGranted: Bool {
        OnboardingPermissionKind.required.allSatisfy { permissions.status(for: $0).isGranted }
    }

    var hasSelectedOnboardingMicrophone: Bool {
        defaults.audioInputModeRawValue == AudioInputMode.custom.rawValue && defaults.selectedAudioDeviceUID != nil
    }

    var currentStepNumber: Int {
        if stage == .experience {
            return experienceStepNumber(for: normalizedExperienceStepIndex)
        }

        if stage == .contextAwareness {
            return contextAwarenessStepNumber
        }

        if stage == .trust {
            return OnboardingStage.baseStepCount + activeExperienceSteps.count + contextAwarenessStepCount + 1
        }

        return stage.stepNumber
    }

    var totalStepCount: Int {
        OnboardingStage.baseStepCount + activeExperienceSteps.count + contextAwarenessStepCount + 1
    }

    var experienceStep: OnboardingExperienceStep {
        if activeExperienceSteps.indices.contains(normalizedExperienceStepIndex) {
            return activeExperienceSteps[normalizedExperienceStepIndex]
        }

        return OnboardingExperienceCatalog.steps[0]
    }

    var experienceModeTemplate: StarterModeTemplate {
        StarterModeCatalog.templates.first { $0.kind == experienceStep.starterModeKind }
            ?? StarterModeCatalog.templates[0]
    }

    var normalizedExperienceStepIndex: Int {
        min(max(experienceStepIndex, 0), max(activeExperienceSteps.count - 1, 0))
    }

    var isLastExperienceStep: Bool {
        normalizedExperienceStepIndex == activeExperienceSteps.count - 1
    }

    var experienceShortcutAction: ShortcutAction {
        experienceStep.shortcutAction(modeTemplate: experienceModeTemplate)
    }

    var shouldSkipCurrentExperienceIntro: Bool {
        experienceStep.shouldSkipShortcutIntro(
            hasConfiguredShortcut: ShortcutStore.shortcut(for: experienceShortcutAction) != nil
        )
    }

    var shouldShowContextAwarenessAfterCurrentExperience: Bool {
        guard experienceStep.showsContextAwarenessAfterCompletion else { return false }
        let nextIndex = normalizedExperienceStepIndex + 1
        return activeExperienceSteps.indices.contains(nextIndex) || isLastExperienceStep
    }

    var shouldShowContextAwarenessBeforeCurrentExperience: Bool {
        let previousIndex = normalizedExperienceStepIndex - 1
        guard activeExperienceSteps.indices.contains(previousIndex) else {
            return false
        }

        return activeExperienceSteps[previousIndex].showsContextAwarenessAfterCompletion
    }

    var isShowingExperienceIntroPhase: Bool {
        isExperienceInIntroPhase && !shouldSkipCurrentExperienceIntro
    }

    var currentExperienceText: Binding<String> {
        Binding(
            get: { [weak self] in
                guard let self else { return "" }
                return experienceTextByKind[experienceStep.kind] ?? experienceStep.initialFieldText
            },
            set: { [weak self] newValue in
                guard let self else { return }
                var updatedText = experienceTextByKind
                updatedText[experienceStep.kind] = newValue
                experienceTextByKind = updatedText
            }
        )
    }

    var isCurrentExperienceComplete: Bool {
        if !experienceStep.requiresTextChangeForCompletion {
            return true
        }

        let text = experienceTextByKind[experienceStep.kind] ?? ""
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let initialText = experienceStep.initialFieldText.trimmingCharacters(in: .whitespacesAndNewlines)

        if !initialText.isEmpty {
            return !trimmedText.isEmpty && trimmedText != initialText
        }

        return !trimmedText.isEmpty
    }

    var onboardingProviderOptions: [AIProvider] {
        let preferredOrder: [AIProvider] = [
            .groq,
            .cerebras,
            .gemini,
            .openAI,
            .openRouter,
            .anthropic,
            .mistral
        ]

        let supportedProviders = AIProvider.allCases.filter { provider in
            provider.supportsEnhancement && provider.requiresAPIKey && provider != .custom
        }

        return supportedProviders.sorted { first, second in
            let firstIndex = preferredOrder.firstIndex(of: first) ?? Int.max
            let secondIndex = preferredOrder.firstIndex(of: second) ?? Int.max

            if firstIndex != secondIndex {
                return firstIndex < secondIndex
            }

            return first.rawValue < second.rawValue
        }
    }

    var transcriptionSetupKind: OnboardingTranscriptionSetupKind {
        OnboardingTranscriptionSetupKind(rawValue: storedTranscriptionSetupKind) ?? .local
    }

    var onboardingTranscriptionProviderOptions: [any CloudProvider] {
        let preferredOrder = [
            "AssemblyAI", "Cartesia", "Deepgram", "ElevenLabs", "Soniox",
            "Speechmatics", "xAI", "Mistral", "Groq", "Gemini", "Zoom Scribe"
        ]

        return CloudProviderRegistry.allProviders.sorted { first, second in
            let firstIndex = preferredOrder.firstIndex(of: first.providerKey) ?? Int.max
            let secondIndex = preferredOrder.firstIndex(of: second.providerKey) ?? Int.max
            if firstIndex != secondIndex { return firstIndex < secondIndex }
            return first.providerKey < second.providerKey
        }
    }

    var selectedOnboardingTranscriptionProvider: (any CloudProvider)? {
        if let storedProvider = onboardingTranscriptionProviderOptions.first(where: {
            $0.providerKey.caseInsensitiveCompare(storedOnboardingTranscriptionProvider) == .orderedSame
        }) {
            return storedProvider
        }

        return recommendedOnboardingTranscriptionProvider ?? onboardingTranscriptionProviderOptions.first
    }

    var selectedOnboardingTranscriptionModel: (any TranscriptionModel)? {
        switch transcriptionSetupKind {
        case .local:
            return requiredTranscriptionModel
        case .cloud:
            guard let provider = selectedOnboardingTranscriptionProvider else { return nil }
            return selectedTranscriptionModel(for: provider)
        }
    }

    var selectedOnboardingTranscriptionModelName: String? {
        selectedOnboardingTranscriptionModel?.selectionKey
    }

    var selectedOnboardingTranscriptionUsesRealtime: Bool {
        guard let model = selectedOnboardingTranscriptionModel else { return true }
        return TranscriptionRealtimeSupport.isEnabled(for: model)
    }

    var selectedOnboardingTranscriptionLanguage: String {
        guard let model = selectedOnboardingTranscriptionModel else { return "auto" }
        return TranscriptionLanguageSupport.validLanguageOrFallback("auto", for: model)
    }

    var recommendedOnboardingTranscriptionProvider: (any CloudProvider)? {
        onboardingTranscriptionProviderOptions.first {
            $0.providerKey.caseInsensitiveCompare("AssemblyAI") == .orderedSame
        }
    }

    var activeExperienceSteps: [OnboardingExperienceStep] {
        if hasSkippedAPISetup && !isSelectedAPIProviderVerified {
            return OnboardingExperienceCatalog.steps.filter { !$0.requiresVerifiedAPIProvider }
        }

        return OnboardingExperienceCatalog.steps
    }

    private var contextAwarenessInsertionIndices: [Int] {
        activeExperienceSteps.indices.compactMap { index in
            guard activeExperienceSteps[index].showsContextAwarenessAfterCompletion else {
                return nil
            }

            return index + 1
        }
    }

    private var contextAwarenessStepCount: Int {
        contextAwarenessInsertionIndices.count
    }

    private var contextAwarenessStepNumber: Int {
        guard let insertionIndex = contextAwarenessInsertionIndices.first else {
            return OnboardingStage.baseStepCount + activeExperienceSteps.count + 1
        }

        return OnboardingStage.baseStepCount + insertionIndex + 1
    }

    private func experienceStepNumber(for index: Int) -> Int {
        let priorContextScreens = contextAwarenessInsertionIndices.filter { $0 <= index }.count
        return OnboardingStage.baseStepCount + index + priorContextScreens + 1
    }

    var selectedOnboardingProvider: AIProvider {
        if let storedProvider = AIProvider(rawValue: storedOnboardingAIProvider),
            onboardingProviderOptions.contains(storedProvider)
        {
            return storedProvider
        }

        if onboardingProviderOptions.contains(.groq) {
            return .groq
        }

        return onboardingProviderOptions.first ?? .groq
    }

    var requiredTranscriptionModel: FluidAudioModel? {
        TranscriptionModelRegistry.models
            .compactMap { $0 as? FluidAudioModel }
            .first { $0.name == StarterModeFactory.defaultTranscriptionModelName }
    }

    func selectedOnboardingTranscriptionProviderKeyBinding() -> Binding<String> {
        Binding(
            get: { [weak self] in
                self?.selectedOnboardingTranscriptionProvider?.providerKey ?? ""
            },
            set: { [weak self] providerKey in
                self?.flow.selectOnboardingTranscriptionProvider(providerKey)
            }
        )
    }

    func selectedTranscriptionModel(for provider: any CloudProvider) -> CloudModel? {
        provider.models.first(where: \.supportsStreaming) ?? provider.models.first
    }

    func selectedOnboardingProviderBinding(aiService: AIService) -> Binding<AIProvider> {
        Binding(
            get: { [weak self] in
                self?.selectedOnboardingProvider ?? .groq
            },
            set: { [weak self] provider in
                self?.flow.selectOnboardingProvider(provider, aiService: aiService)
            }
        )
    }

    func isTranscriptionModelDownloaded(using modelManager: FluidAudioModelManager) -> Bool {
        guard let requiredTranscriptionModel else { return false }
        return modelManager.isFluidAudioModelDownloaded(requiredTranscriptionModel)
    }

    func isTranscriptionSetupReady(isTranscriptionModelDownloaded: Bool) -> Bool {
        switch transcriptionSetupKind {
        case .local:
            return isTranscriptionModelDownloaded
        case .cloud:
            guard selectedOnboardingTranscriptionModel != nil else { return false }
            return isSelectedTranscriptionProviderVerified
        }
    }

    func isReadyForExperience(isTranscriptionSetupReady: Bool) -> Bool {
        requiredPermissionsGranted && hasSelectedOnboardingMicrophone && isTranscriptionSetupReady
            && (isSelectedAPIProviderVerified || hasSkippedAPISetup)
    }

    func canFinishSetup(isTranscriptionSetupReady: Bool) -> Bool {
        requiredPermissionsGranted && hasSelectedOnboardingMicrophone
            && (hasSkippedModelSetup || isReadyForExperience(isTranscriptionSetupReady: isTranscriptionSetupReady))
    }

    func isCurrentExperienceReady(isTranscriptionSetupReady: Bool) -> Bool {
        isReadyForExperience(isTranscriptionSetupReady: isTranscriptionSetupReady) && isExperienceModeInstalled
            && hasExperienceModeShortcut
    }

}

enum OnboardingStorageKeys {
    static let stage = "onboardingStage"
    static let activePermission = "onboardingActivePermission"
    static let requestedScreenRecording = "onboardingRequestedScreenRecording"
    static let experienceIndex = "onboardingExperienceIndex"
    static let aiProvider = "onboardingAIProvider"
    static let transcriptionSetupKind = "onboardingTranscriptionSetupKind"
    static let transcriptionProvider = "onboardingTranscriptionProvider"
    static let skippedModelSetup = "onboardingSkippedModelSetup"
    static let skippedAPISetup = "onboardingSkippedAPISetup"

    static let onboardingKeys = [
        stage,
        activePermission,
        requestedScreenRecording,
        aiProvider,
        transcriptionSetupKind,
        transcriptionProvider,
        skippedAPISetup, skippedModelSetup, experienceIndex,
        "onboardingStarterModeIndex"
    ]
}

enum OnboardingTranscriptionSetupKind: String, CaseIterable, Identifiable {
    case local
    case cloud

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .local:
            return "Local"
        case .cloud:
            return "Cloud"
        }
    }
}
