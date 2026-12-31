import Carbon.HIToolbox
import Cocoa
import SwiftUI
import SwiftData

@MainActor
struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var updaterViewModel: UpdaterViewModel
    @EnvironmentObject private var menuBarManager: MenuBarManager
    @EnvironmentObject private var recordingShortcutManager: RecordingShortcutManager
    @EnvironmentObject private var recorderUIManager: RecorderUIManager
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager
    @EnvironmentObject private var enhancementService: AIEnhancementService
    @ObservedObject private var launchAtLoginManager = LaunchAtLoginManager.shared
    @ObservedObject private var mediaController = MediaController.shared
    @ObservedObject private var playbackController = PlaybackController.shared
    @AppStorage(OnboardingSettings.completedV2Key) private var hasCompletedOnboardingV2 = true
    @AppStorage("enableAnnouncements") private var enableAnnouncements = true
    @AppStorage("restoreClipboardAfterPaste") private var restoreClipboardAfterPaste = true
    @AppStorage("clipboardRestoreDelay") private var clipboardRestoreDelay = 2.0
    @AppStorage(SmartPunctuation.settingsKey) private var smartPunctuationEnabled = false
    @AppStorage(PasteMethod.userDefaultsKey) private var pasteMethodRawValue = PasteMethod.standard.rawValue
    @AppStorage(AppAppearancePreference.userDefaultsKey) private var appAppearancePreference = AppAppearancePreference
        .system
    @AppStorage(AppLanguagePreference.userDefaultsKey) private var appLanguagePreference = AppLanguagePreference
        .systemValue
    @AppStorage(RecorderDisplaySettingsKeys.showLiveTranscript) private var showLiveTranscript = true
    @AppStorage(RecorderDisplaySettingsKeys.showActiveMicrophone) private var showActiveMicrophone = true
    @AppStorage(FinishAndSendSettings.key) private var finishAndSendKey = FinishAndSendKey.none.rawValue
    @State private var showResetOnboardingAlert = false
    @State private var showLanguageRestartAlert = false
    @State private var cancelRecordingShortcutRecorderResetID = 0
    @State private var isImportingSettings = false

    @State private var isRestoreClipboardExpanded = false

    var body: some View {
        SettingsPage(title: "Settings") {
            SettingsSection {
                LabeledContent("Primary Shortcut") {
                    HStack(spacing: 6) {
                        shortcutModePicker(binding: $recordingShortcutManager.primaryRecordingShortcutMode)
                        ShortcutRecorder(action: .primaryRecording) {
                            recordingShortcutManager.primaryRecordingShortcut = .custom
                            recordingShortcutManager.updateShortcutStatus()
                        }
                        .controlSize(.small)
                    }
                }
                .searchAnchor(.primaryShortcut)

                if recordingShortcutManager.secondaryRecordingShortcut != .none {
                    LabeledContent("Secondary Shortcut") {
                        HStack(spacing: 6) {
                            shortcutModePicker(binding: $recordingShortcutManager.secondaryRecordingShortcutMode)
                            ShortcutRecorder(action: .secondaryRecording) {
                                recordingShortcutManager.secondaryRecordingShortcut = .custom
                                recordingShortcutManager.updateShortcutStatus()
                            }
                            .controlSize(.small)
                            Button {
                                withAnimation { recordingShortcutManager.secondaryRecordingShortcut = .none }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.body)
                                    .foregroundStyle(AppTheme.Text.muted)
                            }
                            .buttonStyle(.plain)
                            .help("Remove")
                        }
                    }
                    .searchAnchor(.secondaryShortcut)
                } else {
                    LabeledContent("Secondary Shortcut") {
                        Button {
                            withAnimation { recordingShortcutManager.secondaryRecordingShortcut = .custom }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.caption.weight(.bold))
                                Text("Add")
                            }
                        }
                    }
                    .searchAnchor(.secondaryShortcut)
                }

            } header: {
                HStack(spacing: 4) {
                    Text("Shortcuts")
                    InfoTip("Supports keyboard combinations and mouse buttons.")
                }
            }

            SettingsSection("Additional Shortcuts") {
                LabeledContent("Paste Last Transcription (Original)") {
                    ShortcutRecorder(action: .pasteLastTranscription) {
                        recordingShortcutManager.updateShortcutStatus()
                    }
                    .controlSize(.small)
                }
                .searchAnchor(.pasteLastOriginal)

                LabeledContent("Paste Last Transcription (Enhanced)") {
                    ShortcutRecorder(action: .pasteLastEnhancement) {
                        recordingShortcutManager.updateShortcutStatus()
                    }
                    .controlSize(.small)
                }
                .searchAnchor(.pasteLastEnhanced)

                LabeledContent("Retry Last Transcription") {
                    ShortcutRecorder(action: .retryLastTranscription) {
                        recordingShortcutManager.updateShortcutStatus()
                    }
                    .controlSize(.small)
                }
                .searchAnchor(.retryLastTranscription)

                LabeledContent {
                    HStack(spacing: 8) {
                        ShortcutRecorder(
                            action: .cancelRecorder,
                            defaultShortcut: Self.defaultCancelRecordingShortcut
                        )
                        .id(cancelRecordingShortcutRecorderResetID)
                        .controlSize(.small)

                        Button {
                            RecorderPanelShortcutManager.resetEscapeConfirmationHint()
                            ShortcutStore.setShortcut(nil, for: .cancelRecorder)
                            cancelRecordingShortcutRecorderResetID += 1
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(AppTheme.Text.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Reset to default")
                    }
                } label: {
                    HStack(spacing: 2) {
                        Text("Cancel Recording")
                        InfoTip(
                            "The assigned shortcut cancels the recording. Resetting restores the default double-Escape behavior."
                        )
                    }
                }
                .searchAnchor(.cancelRecording)

            }

            SettingsSection("Pasting") {
                SettingsPicker(
                    selection: $finishAndSendKey,
                    options: FinishAndSendKey.allCases.map(\.rawValue),
                    title: { FinishAndSendKey(rawValue: $0)?.displayName ?? $0 }
                ) {
                    HStack(spacing: 4) {
                        Text("Auto Send")
                        InfoTip("Press Return while recording to stop and deliver the result. VoiceInk will then paste the result and press the selected key to send it. Choose None to disable this feature.")
                    }
                }
                .searchAnchor(.autoSend)

                ExpandableSettingsRow(
                    isExpanded: $isRestoreClipboardExpanded,
                    isEnabled: $restoreClipboardAfterPaste,
                    label: "Keep Clipboard Content",
                    infoMessage:
                        "Default and AppleScript temporarily use the clipboard to paste transcription. When enabled, this restores your previous clipboard content after the selected delay. Both typing methods leave the clipboard unchanged.",
                    infoURL: DocsLink.clipboardIssues
                ) {
                    SettingsPicker(
                        "Restore Delay",
                        selection: $clipboardRestoreDelay,
                        options: [0.25, 0.5, 1, 2, 3, 4, 5],
                        title: { Self.restoreDelayTitle($0) }
                    )
                }
                .disabled(!(PasteMethod(rawValue: pasteMethodRawValue)?.usesClipboard ?? true))
                .searchAnchor(.keepClipboardContent)

                Toggle(isOn: $smartPunctuationEnabled) {
                    HStack(spacing: 4) {
                        Text("Smart Punctuation")
                        InfoTip(LocalizedStringKey("Adjust capitalization, punctuation, and spacing to fit the surrounding text when pasting. If context is unavailable, your text is pasted unchanged."))
                    }
                }
                .searchAnchor(.smartPunctuation)

                SettingsPicker(
                    selection: $pasteMethodRawValue,
                    options: PasteMethod.allCases.map(\.rawValue),
                    title: { PasteMethod(rawValue: $0)?.displayName ?? $0 }
                ) {
                    HStack(spacing: 4) {
                        Text("Paste Method")
                        InfoTip(
                            "Default uses Cmd+V. AppleScript offers another way to paste. Direct Typing enters text without using the clipboard and may not work in every app. Remote Desktop Typing is for remote desktops and virtual machines. Characters it cannot type are simplified or skipped.",
                            learnMoreURL: DocsLink.clipboardIssues
                        )
                    }
                }
                .onChange(of: pasteMethodRawValue) { _, newValue in
                    guard let method = PasteMethod(rawValue: newValue) else {
                        pasteMethodRawValue = PasteMethod.standard.rawValue
                        return
                    }
                    PasteMethod.setCurrent(method)
                }
                .searchAnchor(.pasteMethod)
            }

            SettingsSection("Interface") {
                SettingsPicker(
                    "Appearance",
                    selection: $appAppearancePreference,
                    options: AppAppearancePreference.allCases,
                    title: { $0.displayName }
                )
                .onChange(of: appAppearancePreference) { _, newValue in
                    newValue.apply()
                }
                .searchAnchor(.appearance)

                SettingsPicker(
                    "Language",
                    selection: $appLanguagePreference,
                    options: AppLanguagePreference.availableOptions.map(\.id),
                    title: { id in
                        AppLanguagePreference.availableOptions.first { $0.id == id }?.displayName ?? id
                    }
                )
                .onChange(of: appLanguagePreference) { oldValue, newValue in
                    guard oldValue != newValue else { return }
                    let normalizedValue = AppLanguagePreference.normalizedRawValue(newValue)
                    if normalizedValue != newValue {
                        appLanguagePreference = normalizedValue
                        return
                    }
                    AppLanguagePreference.apply(rawValue: normalizedValue)
                    showLanguageRestartAlert = true
                }
                .searchAnchor(.appLanguage)

                SettingsPicker(
                    "Recorder Style",
                    selection: $recorderUIManager.recorderPanelStyle,
                    options: RecorderPanelStyle.allCases,
                    title: { $0.displayName }
                )
                .searchAnchor(.recorderStyle)

                Toggle(isOn: $showLiveTranscript) {
                    HStack(spacing: 4) {
                        Text("Live Text Display")
                        InfoTip("Shows live text while recording with realtime models.")
                    }
                }
                .searchAnchor(.liveTextDisplay)

                Toggle(isOn: $showActiveMicrophone) {
                    HStack(spacing: 4) {
                        Text("Active Microphone Display")
                        InfoTip("Shows the active microphone name in the mini recorder while recording.")
                    }
                }
                .searchAnchor(.activeMicrophoneDisplay)
            }

            SettingsSection("General") {
                Toggle("Hide Dock Icon", isOn: $menuBarManager.isMenuBarOnly)
                    .searchAnchor(.hideDockIcon)

                Toggle(
                    String(localized: "Launch at Login"),
                    isOn: Binding(
                        get: { launchAtLoginManager.isEnabled },
                        set: { launchAtLoginManager.setEnabled($0) }
                    )
                )
                .disabled(launchAtLoginManager.isUpdating)
                .searchAnchor(.launchAtLogin)

                Toggle(
                    "Automatically Check for Updates",
                    isOn: Binding(
                        get: { updaterViewModel.automaticallyChecksForUpdates },
                        set: { updaterViewModel.setAutomaticallyChecksForUpdates($0) }
                    ))
                    .help(
                        UpdaterViewModel.isSupported
                            ? Text("Checks for updates in the background while VoiceInk is running.")
                            : Text("Builds from source don't update themselves. Pull the new code and rebuild.")
                    )
                    .disabled(!UpdaterViewModel.isSupported)
                    .searchAnchor(.automaticUpdates)

                Toggle("Show Announcements", isOn: $enableAnnouncements)
                    .onChange(of: enableAnnouncements) { _, newValue in
                        if newValue {
                            AnnouncementsService.shared.start()
                        } else {
                            AnnouncementsService.shared.stop()
                        }
                    }
                    .searchAnchor(.showAnnouncements)

                LabeledContent("Software Update") {
                    Button("Check for Updates") {
                        updaterViewModel.checkForUpdates()
                    }
                    .disabled(!updaterViewModel.canCheckForUpdates)
                }
                .searchAnchor(.checkForUpdates)

                LabeledContent("Reset Onboarding") {
                    Button("Reset") {
                        showResetOnboardingAlert = true
                    }
                }
                .searchAnchor(.resetOnboarding)
            }

            SettingsSection(
                "Backup",
                footer: "Export all settings, or choose specific categories when importing a backup."
            ) {
                LabeledContent("Export Settings") {
                    Button("Export") {
                        Task {
                            await ImportExportService.shared.exportSettings(
                                enhancementService: enhancementService,
                                recordingShortcutManager: recordingShortcutManager,
                                menuBarManager: menuBarManager,
                                mediaController: mediaController,
                                playbackController: playbackController,
                                recorderUIManager: recorderUIManager,
                                modelContext: modelContext
                            )
                        }
                    }
                }
                .searchAnchor(.exportSettings)

                LabeledContent("Import Settings") {
                    Button("Import") {
                        guard !isImportingSettings else { return }
                        isImportingSettings = true
                        Task { @MainActor in
                            defer { isImportingSettings = false }
                            await ImportExportService.shared.importSettings(
                                enhancementService: enhancementService,
                                recordingShortcutManager: recordingShortcutManager,
                                menuBarManager: menuBarManager,
                                mediaController: mediaController,
                                playbackController: playbackController,
                                recorderUIManager: recorderUIManager,
                                modelContext: modelContext,
                                transcriptionModelManager: transcriptionModelManager
                            )
                        }
                    }
                    .disabled(isImportingSettings)
                }
                .searchAnchor(.importSettings)
            }

            SettingsSection("Diagnostics") {
                DiagnosticsSettingsView()
                    .searchAnchor(.diagnostics)
            }
        }
        .searchScrollTarget()
        .alert("Reset Onboarding", isPresented: $showResetOnboardingAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                DispatchQueue.main.async {
                    hasCompletedOnboardingV2 = false
                }
            }
        } message: {
            Text("You'll see the introduction screens again the next time you launch the app.")
        }
        .alert("Restart VoiceInk to Apply Language", isPresented: $showLanguageRestartAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your language change will take full effect after you quit and reopen VoiceInk.")
        }
    }

    private static let defaultCancelRecordingShortcut = Shortcut.key(
        keyCode: UInt16(kVK_Escape),
        modifierFlags: []
    )

    private func shortcutModePicker(binding: Binding<RecordingShortcutManager.Mode>) -> some View {
        SettingsMenuPicker(selection: binding, options: RecordingShortcutManager.Mode.allCases) { $0.displayName }
    }

    private static func restoreDelayTitle(_ delay: Double) -> String {
        switch delay {
        case 0.25: String(localized: "250ms")
        case 0.5: String(localized: "500ms")
        case 1: String(localized: "1s")
        case 2: String(localized: "2s")
        case 3: String(localized: "3s")
        case 4: String(localized: "4s")
        case 5: String(localized: "5s")
        default: String(format: "%gs", delay)
        }
    }
}
