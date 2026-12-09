import Carbon.HIToolbox
import Cocoa
import SwiftData
import SwiftUI

@MainActor
struct SettingsView: View {
    @Environment(\.modelContext) private var modelContext
    @EnvironmentObject private var updaterViewModel: UpdaterViewModel
    @EnvironmentObject private var menuBarManager: MenuBarManager
    @EnvironmentObject private var recordingShortcutManager: RecordingShortcutManager
    @EnvironmentObject private var recorderUIManager: RecorderUIManager
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager
    @EnvironmentObject private var enhancementService: AIEnhancementService
    @EnvironmentObject private var engine: VoiceInkEngine
    @ObservedObject private var launchAtLoginManager = LaunchAtLoginManager.shared
    @ObservedObject private var mediaController = MediaController.shared
    @ObservedObject private var playbackController = PlaybackController.shared
    @AppStorage(OnboardingSettings.completedV2Key) private var hasCompletedOnboardingV2 = true
    @AppStorage("enableAnnouncements") private var enableAnnouncements = true
    @AppStorage(PasteTargetSettings.key) private var pinPasteTargetToRecordStart = true
    @AppStorage(PasteTargetSettings.remoteClipboardPushCommandKey) private var remoteClipboardPushCommand = ""
    @AppStorage("restoreClipboardAfterPaste") private var restoreClipboardAfterPaste = true
    @AppStorage("clipboardRestoreDelay") private var clipboardRestoreDelay = 2.0
    @AppStorage(SmartPunctuation.settingsKey) private var smartPunctuationEnabled = false
    @AppStorage(PasteMethod.userDefaultsKey) private var pasteMethodRawValue = PasteMethod.standard.rawValue
    @AppStorage(AppAppearancePreference.userDefaultsKey) private var appAppearancePreference = AppAppearancePreference
        .system
    @AppStorage(AppLanguagePreference.userDefaultsKey) private var appLanguagePreference = AppLanguagePreference
        .systemValue
    @AppStorage(RecorderDisplaySettingsKeys.showLiveTranscript) private var showLiveTranscript = true
    @AppStorage(FinishAndSendSettings.key) private var finishAndSendKey = FinishAndSendKey.none.rawValue
    @State private var showResetOnboardingAlert = false
    @State private var showLanguageRestartAlert = false
    @State private var cancelRecordingShortcutRecorderResetID = 0
    @State private var isImportingSettings = false

    @State private var isRestoreClipboardExpanded = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Appearance") {
                    AppearancePicker(selection: $appAppearancePreference)
                        .onChange(of: appAppearancePreference) {
                            _, newValue in newValue.apply()
                        }

                    LabeledContent("Language") {
                        Picker("Language", selection: $appLanguagePreference) {
                            ForEach(AppLanguagePreference.availableOptions) { option in
                                Text(option.displayName).tag(option.id)
                            }
                        }
                        .labelsHidden()
                    }
                    .pickerStyle(.menu)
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

                    RecorderStylePicker(selection: $recorderUIManager.recorderPanelStyle)

                    Toggle(isOn: $showLiveTranscript) {
                        HStack(spacing: 4) {
                            Text("Live Text Display")
                            InfoTip("Shows live text while recording with realtime models.")
                        }
                    }
                }

                Section {
                    LabeledContent("Primary Shortcut") {
                        HStack(spacing: 8) {
                            Spacer()
                            shortcutModePicker(binding: $recordingShortcutManager.primaryRecordingShortcutMode)
                            ShortcutRecorder(action: .primaryRecording) {
                                recordingShortcutManager.primaryRecordingShortcut = .custom
                                recordingShortcutManager.updateShortcutStatus()
                            }
                            .controlSize(.small)
                        }
                    }

                    if recordingShortcutManager.secondaryRecordingShortcut != .none {
                        LabeledContent("Secondary Shortcut") {
                            HStack(spacing: 8) {
                                Spacer()
                                shortcutModePicker(binding: $recordingShortcutManager.secondaryRecordingShortcutMode)
                                ShortcutRecorder(action: .secondaryRecording) {
                                    recordingShortcutManager.secondaryRecordingShortcut = .custom
                                    recordingShortcutManager.updateShortcutStatus()
                                }
                                .controlSize(.small)
                                Button {
                                    withAnimation { recordingShortcutManager.secondaryRecordingShortcut = .none }
                                } label: {
                                    Image(appSymbol: "minus.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if recordingShortcutManager.secondaryRecordingShortcut == .none {
                        Button("Add Second Shortcut") {
                            withAnimation { recordingShortcutManager.secondaryRecordingShortcut = .custom }
                        }
                    }

                    LabeledContent {
                        HStack(spacing: 8) {
                            ShortcutRecorder(action: .rawRecording) {
                                recordingShortcutManager.updateShortcutStatus()
                            }
                            .controlSize(.small)

                            if recordingShortcutManager.rawRecordingShortcut != nil {
                                Button {
                                    ShortcutStore.setShortcut(nil, for: .rawRecording)
                                } label: {
                                    Image(appSymbol: "minus.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Clear shortcut")
                                .accessibilityLabel("Clear Dictate Without Processing shortcut")
                            }
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text("Dictate Without Processing")
                            InfoTip(
                                "Records like the primary shortcut, in its mode, and pastes the transcript as heard: no filler-word or tag cleanup, vocabulary correction, formatting, word replacements, trigger words or AI enhancement."
                            )
                        }
                    }

                    shortcutAvailabilityIssue

                } header: {
                    HStack(spacing: 4) {
                        Text("Shortcuts")
                        InfoTip("Supports keyboard combinations and mouse buttons.")
                    }
                }

                Section("Additional Shortcuts") {
                    LabeledContent("Paste Last Transcription (Original)") {
                        ShortcutRecorder(action: .pasteLastTranscription) {
                            recordingShortcutManager.updateShortcutStatus()
                        }
                        .controlSize(.small)
                    }

                    LabeledContent("Paste Last Transcription (Enhanced)") {
                        ShortcutRecorder(action: .pasteLastEnhancement) {
                            recordingShortcutManager.updateShortcutStatus()
                        }
                        .controlSize(.small)
                    }

                    LabeledContent("Retry Last Transcription") {
                        ShortcutRecorder(action: .retryLastTranscription) {
                            recordingShortcutManager.updateShortcutStatus()
                        }
                        .controlSize(.small)
                    }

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
                                Image(appSymbol: "arrow.counterclockwise")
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

                }

                Section("Pasting") {
                    Toggle(isOn: $pinPasteTargetToRecordStart) {
                        HStack(spacing: 4) {
                            Text("Paste Into Original Application")
                            InfoTip(
                                "Returns to the application focused when recording began. The original window or text field is not guaranteed. If activation fails, the transcription stays on the clipboard. Turn off to use the application focused when delivery begins."
                            )
                        }
                    }
                    .accessibilityLabel("Paste Into Original Application")

                    LabeledContent("Screen Sharing Clipboard Push") {
                        TextField("Optional shell command", text: $remoteClipboardPushCommand)
                            .textFieldStyle(.roundedBorder)
                            .help("Runs only for Apple's Screen Sharing. Receives transcription on standard input, with a 3-second timeout. Leave blank to use shared clipboard synchronization. Configure access separately; use noninteractive commands.")
                    }

                    LabeledContent {
                        Picker("Auto Send", selection: $finishAndSendKey) {
                            ForEach(FinishAndSendKey.allCases, id: \.self) { key in
                                Text(key.displayName).tag(key.rawValue)
                            }
                        }
                        .labelsHidden()
                    } label: {
                        HStack(spacing: 4) {
                            Text("Auto Send")
                            InfoTip(
                                "Press Return while recording to stop and deliver the result. VoiceInk will then paste the result and press the selected key to send it. Choose None to disable this feature."
                            )
                        }
                    }

                    ExpandableSettingsRow(
                        isExpanded: $isRestoreClipboardExpanded,
                        isEnabled: $restoreClipboardAfterPaste,
                        label: "Keep Clipboard Content",
                        infoMessage:
                            "Default and AppleScript temporarily use the clipboard to paste transcription. When enabled, this restores your previous clipboard content after the selected delay. Both typing methods leave the clipboard unchanged.",
                        infoURL: DocsLink.clipboardIssues
                    ) {
                        LabeledContent("Restore Delay") {
                            Picker("Restore Delay", selection: $clipboardRestoreDelay) {
                                Text("250ms").tag(0.25)
                                Text("500ms").tag(0.5)
                                Text("1s").tag(1.0)
                                Text("2s").tag(2.0)
                                Text("3s").tag(3.0)
                                Text("4s").tag(4.0)
                                Text("5s").tag(5.0)
                            }
                            .labelsHidden()
                        }
                    }
                    .disabled(!(PasteMethod(rawValue: pasteMethodRawValue)?.usesClipboard ?? true))

                    Toggle(isOn: $smartPunctuationEnabled) {
                        HStack(spacing: 4) {
                            Text("Smart Punctuation")
                            InfoTip(LocalizedStringKey("Adjust capitalization, punctuation, and spacing to fit the surrounding text when pasting. If context is unavailable, your text is pasted unchanged."))
                        }
                    }

                    LabeledContent {
                        Picker("Paste Method", selection: $pasteMethodRawValue) {
                            ForEach(PasteMethod.allCases) { method in
                                Text(method.displayName).tag(method.rawValue)
                            }
                        }
                        .labelsHidden()
                    } label: {
                        HStack(spacing: 4) {
                            Text("Paste Method")
                            InfoTip(
                                "Default uses Cmd+V. AppleScript offers another way to paste. Direct Typing enters text without using the clipboard and may not work in every app. Remote Desktop Typing is for remote desktops and virtual machines. Characters it cannot type are simplified or skipped.",
                                learnMoreURL: DocsLink.clipboardIssues
                            )
                        }
                    }
                    .pickerStyle(.menu)
                    .onChange(of: pasteMethodRawValue) { _, newValue in
                        guard let method = PasteMethod(rawValue: newValue) else {
                            pasteMethodRawValue = PasteMethod.standard.rawValue
                            return
                        }
                        PasteMethod.setCurrent(method)
                    }
                }

                Section("General") {
                    Toggle("Hide Dock Icon", isOn: Binding(
                        get: { menuBarManager.isMenuBarOnly },
                        set: { menuBarManager.setDockIconHidden($0) }
                    ))

                    Toggle("Hide Menu Bar Icon", isOn: Binding(
                        get: { !menuBarManager.showMenuBarIcon },
                        set: { menuBarManager.setMenuBarIconVisible(!$0) }
                    ))

                    Toggle(
                        String(localized: "Launch at Login"),
                        isOn: Binding(
                            get: { launchAtLoginManager.isEnabled },
                            set: { launchAtLoginManager.setEnabled($0) }
                        )
                    )
                    .disabled(launchAtLoginManager.isUpdating)

                    Toggle(
                        "Automatically Check for Updates",
                        isOn: Binding(
                            get: { updaterViewModel.automaticallyChecksForUpdates },
                            set: { updaterViewModel.setAutomaticallyChecksForUpdates($0) }
                        ))
                        .help("Checks for updates in the background while VoiceInk is running.")

                    Toggle("Show Announcements", isOn: $enableAnnouncements)
                        .onChange(of: enableAnnouncements) { _, newValue in
                            if newValue {
                                AnnouncementsService.shared.start()
                            } else {
                                AnnouncementsService.shared.stop()
                            }
                        }

                    HStack {
                        Button("Check for Updates") {
                            updaterViewModel.checkForUpdates()
                        }
                        .disabled(!updaterViewModel.canCheckForUpdates)

                        Button("Reset Onboarding") {
                            showResetOnboardingAlert = true
                        }
                    }
                }

                Section {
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
                } header: {
                    Text("Backup")
                } footer: {
                    Text("Export all settings, or choose specific categories when importing a backup.")
                }

                ConfigurationFileSettingsView()

                Section("Diagnostics") {
                    MicrophoneDiagnosticView(engine: engine)
                    DiagnosticsSettingsView()
                }
            }
            .formStyle(AppSettingsFormStyle())
        }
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

    @ViewBuilder
    private var shortcutAvailabilityIssue: some View {
        let availability = recordingShortcutManager.hotkeyAvailability
        if let action = availability.issueAction {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Label(availability.message, appSymbol: "exclamationmark.triangle")
                    .frame(maxWidth: .infinity, alignment: .leading)
                switch action {
                case .openAccessibilitySettings:
                    Button("Open Accessibility Settings") {
                        engine.captureReadiness.openPrivacySettings(.accessibility)
                    }
                case .restart:
                    RestartVoiceInkButton(engine: engine)
                case .refresh:
                    Button("Refresh") { recordingShortcutManager.updateShortcutStatus() }
                }
            }
            .livePermissionRefresh(isActive: availability.needsLivePermissionRefresh)
        }
    }

    @ViewBuilder
    private func shortcutModePicker(binding: Binding<RecordingShortcutManager.Mode>) -> some View {
        Picker("", selection: binding) {
            ForEach(RecordingShortcutManager.Mode.allCases, id: \.self) { mode in
                Text(mode.displayName).tag(mode)
            }
        }
        .labelsHidden()
        .fixedSize()
    }
}

extension Text {
    func settingsDescription() -> some View {
        self
            .font(.system(size: 12))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
