import SwiftUI

struct ModelSettingsPanel: View {
    @EnvironmentObject private var navigation: MainWindowNavigation
    @State private var selectedTab: ModelSettingsTab = .transcription

    var body: some View {
        VStack(spacing: 0) {
            ModelSettingsTabBar(selection: $selectedTab)

            switch selectedTab {
            case .transcription:
                TranscriptionModelSettingsView()
            case .enhancement:
                EnhancementModelSettingsView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: navigation.modelSettingsRequest, initial: true) { _, request in
            guard let request else { return }
            navigation.modelSettingsRequest = nil
            selectedTab = request == .enhancement ? .enhancement : .transcription
        }
    }
}

private enum ModelSettingsTab: String, CaseIterable, Identifiable {
    case transcription = "Transcription"
    case enhancement = "Enhancement"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .transcription: return "captions.bubble.fill"
        case .enhancement: return "sparkles"
        }
    }
}

private struct ModelSettingsTabBar: View {
    @Binding var selection: ModelSettingsTab

    var body: some View {
        HStack(spacing: 8) {
            ForEach(ModelSettingsTab.allCases) { tab in
                ModelSettingsTabButton(tab: tab, isSelected: selection == tab) {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        selection = tab
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 2)
    }
}

private struct ModelSettingsTabButton: View {
    let tab: ModelSettingsTab
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(isSelected ? AppTheme.Accent.primary : AppTheme.Text.secondary)

                Text(LocalizedStringKey(tab.rawValue))
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? AppTheme.Text.primary : AppTheme.Text.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background { tabBackground }
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var tabBackground: some View {
        if isSelected {
            Capsule(style: .continuous)
                .fill(AppTheme.GroupedCard.fill)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(AppTheme.GroupedCard.border, lineWidth: 1)
                )
                .shadow(color: AppTheme.GroupedCard.shadow, radius: 2, y: 1)
        } else {
            Capsule(style: .continuous)
                .fill(isHovered ? AppTheme.Surface.controlActive : AppTheme.Surface.subtle)
        }
    }
}

private struct TranscriptionModelSettingsView: View {
    @EnvironmentObject private var whisperModelManager: WhisperModelManager

    var body: some View {
        SettingsPanelContent {
            WhisperPromptSettingsSection(whisperPrompt: whisperModelManager.whisperPrompt)

            FillerWordsSettingsSection()

            AdvancedModelSettingsSection()
        }
        .searchScrollTarget()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct WhisperPromptSettingsSection: View {
    @ObservedObject var whisperPrompt: WhisperPrompt
    @State private var promptLanguage = "en"
    @State private var draftPrompt = ""
    @State private var isEditing = false

    private var supportedLanguages: [String: String] {
        LanguageDictionary.forProvider(isMultilingual: true, provider: .whisper)
    }

    private var savedPrompt: String {
        whisperPrompt.getLanguagePrompt(for: promptLanguage)
    }

    var body: some View {
        SettingsSection {
            VStack(alignment: .leading, spacing: 10) {
                let languages = sortedLanguages
                SettingsMenuPicker(selection: $promptLanguage, options: languages.map { $0.key }) { code in
                    languages.first { $0.key == code }?.value ?? code
                }
                .accessibilityLabel("Language")
                .disabled(isEditing)

                if promptLanguage != "auto", isEditing {
                    TextEditor(text: $draftPrompt)
                        .font(.body)
                        .padding(6)
                        .frame(height: 72)
                        .scrollContentBackground(.hidden)
                        .background(AppTheme.Surface.control)
                        .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous)
                                .stroke(AppTheme.Surface.controlActive)
                        }
                        .accessibilityLabel("Whisper Prompt")

                    HStack(spacing: 10) {
                        Spacer()

                        Button("Cancel", role: .cancel) {
                            draftPrompt = savedPrompt
                            isEditing = false
                        }

                        Button("Save") {
                            whisperPrompt.setCustomPrompt(draftPrompt, for: promptLanguage)
                            isEditing = false
                        }
                        .glassPrimaryButton()
                        .keyboardShortcut(.defaultAction)
                    }
                    .controlSize(.small)
                } else if promptLanguage != "auto" {
                    if !savedPrompt.isEmpty {
                        Text(savedPrompt)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button("Edit") {
                        draftPrompt = savedPrompt
                        isEditing = true
                    }
                }
            }
            .padding(.vertical, 2)
            .searchAnchor(.whisperPrompt)
        } header: {
            HStack(spacing: 4) {
                Text("Whisper Prompt")
                InfoTip(
                    LocalizedStringKey(
                        "Only local Whisper models use this. Add example text to guide spelling and style."
                    ),
                    learnMoreURL: "https://cookbook.openai.com/examples/whisper_prompting_guide#comparison-with-gpt-prompting"
                )
            }
        }
        .onAppear {
            selectCurrentTranscriptionLanguage()
        }
        .onChange(of: promptLanguage) { _, _ in
            draftPrompt = savedPrompt
            isEditing = false
        }
    }

    private var sortedLanguages: [(key: String, value: String)] {
        supportedLanguages.sorted { first, second in
            if first.key == "auto" { return true }
            if second.key == "auto" { return false }
            return first.value.localizedCaseInsensitiveCompare(second.value) == .orderedAscending
        }
    }

    private func selectCurrentTranscriptionLanguage() {
        let activeLanguage =
            ModeManager.shared.currentEffectiveConfiguration?.selectedLanguage
            ?? UserDefaults.standard.string(forKey: "SelectedLanguage")
            ?? "en"

        promptLanguage = supportedLanguages[activeLanguage] == nil ? "en" : activeLanguage
    }
}

private struct EnhancementModelSettingsView: View {
    @AppStorage("SkipShortEnhancement") private var isSkipShortEnhancementEnabled = false
    @AppStorage("ShortEnhancementWordThreshold") private var shortEnhancementWordThreshold = 3
    @AppStorage(EnhancementRequestSettings.timeoutKey) private var enhancementTimeoutSeconds =
        EnhancementRequestSettings.defaultTimeoutSeconds
    @AppStorage(EnhancementRequestSettings.retryOnTimeoutKey) private var retryOnTimeout =
        EnhancementRequestSettings.defaultRetryOnTimeout

    var body: some View {
        SettingsPanelContent {
            SettingsSection {
                Toggle(isOn: $isSkipShortEnhancementEnabled.animation(.easeInOut(duration: 0.2))) {
                    HStack(spacing: 4) {
                        Text("Skip short transcriptions")
                        InfoTip(
                            LocalizedStringKey(
                                "Automatically skip AI enhancement when the transcription has very few words. Short phrases like \"yes\", \"thank you\", or quick commands don't benefit from enhancement."
                            )
                        )
                    }
                }
                .searchAnchor(.skipShortEnhancement)

                if isSkipShortEnhancementEnabled {
                    SettingsPicker(
                        "Minimum words",
                        selection: $shortEnhancementWordThreshold,
                        options: Array(1...15)
                    ) { count in
                        String(localized: "\(count) words")
                    }
                }
            } header: {
                Text("Enhancement Settings")
            }

            SettingsSection {
                SettingsPicker(
                    "Timeout duration",
                    selection: $enhancementTimeoutSeconds,
                    options: [3, 5, 7, 10, 15, 20, 30, 40, 50, 60]
                ) { seconds in
                    String(format: String(localized: "%d seconds"), seconds)
                }
                .searchAnchor(.requestTimeout)

                SettingsPicker("On timeout", selection: $retryOnTimeout, options: [false, true]) { retry in
                    retry ? String(localized: "Retry") : String(localized: "Fail immediately")
                }
            } header: {
                HStack(spacing: 4) {
                    Text("Request Timeout")
                    InfoTip(
                        "Set how long to wait for the AI provider to respond. If no response is received within this duration, you can either fail immediately and paste the original transcription, or retry the request up to 3 attempts."
                    )
                }
            }
        }
        .searchScrollTarget()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct AdvancedModelSettingsSection: View {
    @AppStorage("IsVADEnabled") private var isVADEnabled = true
    @AppStorage("AppendTrailingSpace") private var appendTrailingSpace = true
    @AppStorage("PrewarmModelOnWake") private var prewarmModelOnWake = true
    @AppStorage(CloudTranscriptionSettings.timeoutKey) private var cloudTimeout =
        CloudTranscriptionSettings.defaultTimeout

    var body: some View {
        SettingsSection {
            Toggle(isOn: $appendTrailingSpace) {
                HStack(spacing: 4) {
                    Text("Add Space After Paste")
                    InfoTip("Add a trailing space after pasted transcription output.")
                }
            }
            .searchAnchor(.addSpaceAfterPaste)

            Toggle(isOn: $isVADEnabled) {
                HStack(spacing: 4) {
                    Text("Voice Activity Detection (VAD)")
                    InfoTip("Detect speech segments and filter out silence to improve accuracy of local models.")
                }
            }
            .searchAnchor(.voiceActivityDetection)

            Toggle(isOn: $prewarmModelOnWake) {
                HStack(spacing: 4) {
                    Text("Prewarm model (Experimental)")
                    InfoTip(
                        "Turn this on if local transcriptions take longer than expected. It prepares the selected model in the background when the app launches or wakes."
                    )
                }
            }
            .searchAnchor(.prewarmModel)

            SettingsPicker(
                selection: $cloudTimeout,
                options: [10, 30, 60, 120, 300, 600, 1_200, 1_800],
                title: { seconds in
                    switch seconds {
                    case 10: return String(localized: "10 seconds")
                    case 30: return String(localized: "30 seconds")
                    case 60: return String(localized: "1 minute")
                    case 120: return String(localized: "2 minutes")
                    case 300: return String(localized: "5 minutes")
                    case 600: return String(localized: "10 minutes")
                    case 1_200: return String(localized: "20 minutes")
                    default: return String(localized: "30 minutes")
                    }
                }
            ) {
                HStack(spacing: 4) {
                    Text("Timeout")
                    InfoTip(
                        LocalizedStringKey("Set how long to wait for batch cloud transcription to finish. This does not affect local or realtime transcription.")
                    )
                }
            }
            .searchAnchor(.cloudTimeout)
        } header: {
            Text("Advanced")
        }
    }
}
