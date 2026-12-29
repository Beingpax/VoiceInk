import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var engine: VoiceInkEngine
    @EnvironmentObject var recorderUIManager: RecorderUIManager
    @EnvironmentObject var transcriptionModelManager: TranscriptionModelManager
    @EnvironmentObject var whisperModelManager: WhisperModelManager
    @EnvironmentObject var recordingShortcutManager: RecordingShortcutManager
    @EnvironmentObject var menuBarManager: MenuBarManager
    @EnvironmentObject var mainWindowNavigation: MainWindowNavigation
    @EnvironmentObject var updaterViewModel: UpdaterViewModel
    @EnvironmentObject var enhancementService: AIEnhancementService
    @EnvironmentObject var aiService: AIService
    @ObservedObject private var launchAtLoginManager = LaunchAtLoginManager.shared
    @ObservedObject private var modeManager = ModeManager.shared
    @ObservedObject var audioDeviceManager = AudioDeviceManager.shared
    @AppStorage(OnboardingSettings.completedV2Key) private var hasCompletedOnboardingV2 = false

    let onDismiss: () -> Void
    let onContentHeightChange: (CGFloat) -> Void

    @State private var isModeSectionExpanded = false
    @State private var isAudioInputSectionExpanded = false

    init(
        onDismiss: @escaping () -> Void = {},
        onContentHeightChange: @escaping (CGFloat) -> Void = { _ in }
    ) {
        self.onDismiss = onDismiss
        self.onContentHeightChange = onContentHeightChange
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasCompletedOnboardingV2 {
                completedOnboardingMenu
            } else {
                onboardingMenu
            }
        }
        .padding(6)
        .frame(width: MenuBarPanelLayout.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: MenuBarViewHeightKey.self, value: proxy.size.height)
            }
        )
        .onPreferenceChange(MenuBarViewHeightKey.self) { height in
            onContentHeightChange(height)
        }
        .background(VisualEffectView(material: .popover, blendingMode: .behindWindow))
        .clipShape(RoundedRectangle(cornerRadius: MenuBarPanelLayout.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: MenuBarPanelLayout.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private var onboardingMenu: some View {
        MenuBarRow(title: "Complete Onboarding") {
            dismissAndPerform {
                menuBarManager.showMainWindow()
            }
        }

        MenuBarDivider()

        MenuBarRow(title: "Quit VoiceInk") {
            dismissAndPerform {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    @ViewBuilder
    private var completedOnboardingMenu: some View {
        MenuBarRow(title: "Toggle Recorder") {
            dismissAndPerform {
                recorderUIManager.handleToggleRecorderPanelNotification()
            }
        }

        MenuBarDivider()

        MenuBarRow(
            title: String(
                format: String(localized: "Mode: %@"),
                modeManager.currentEffectiveConfiguration?.name ?? String(localized: "None")
            ),
            leadingSystemImage: "sparkles.square.fill.on.square",
            trailingSystemImage: "chevron.up.chevron.down"
        ) {
            isModeSectionExpanded.toggle()
        }

        if isModeSectionExpanded {
            modeSection
        }

        MenuBarRow(
            title: "Audio Input",
            leadingSystemImage: "mic.fill",
            trailingSystemImage: "chevron.up.chevron.down"
        ) {
            isAudioInputSectionExpanded.toggle()
        }

        if isAudioInputSectionExpanded {
            audioInputSection
        }

        MenuBarDivider()

        MenuBarRow(title: "Retry Last Transcription") {
            dismissAndPerform {
                LastTranscriptionService.retryLastTranscription(
                    from: engine.modelContext,
                    transcriptionModelManager: transcriptionModelManager,
                    serviceRegistry: engine.serviceRegistry,
                    enhancementService: enhancementService
                )
            }
        }

        MenuBarRow(
            title: "Copy Last Transcription",
            keyboardShortcut: KeyboardShortcut("c", modifiers: [.command, .shift])
        ) {
            dismissAndPerform {
                LastTranscriptionService.copyLastTranscription(from: engine.modelContext)
            }
        }

        MenuBarRow(
            title: "Quick History",
            keyboardShortcut: KeyboardShortcut("h", modifiers: [.command, .shift])
        ) {
            dismissAndPerform {
                menuBarManager.openQuickHistory()
            }
        }

        MenuBarRow(
            title: menuBarManager.isMenuBarOnly ? "Show Dock Icon" : "Hide Dock Icon",
            keyboardShortcut: KeyboardShortcut("d", modifiers: [.command, .shift])
        ) {
            dismissAndPerform {
                let shouldShowMainWindow = menuBarManager.isMenuBarOnly
                menuBarManager.toggleMenuBarOnly()

                if shouldShowMainWindow {
                    menuBarManager.showMainWindow()
                }
            }
        }

        launchAtLoginRow

        MenuBarDivider()

        MenuBarRow(
            title: "Settings",
            keyboardShortcut: KeyboardShortcut(",", modifiers: .command)
        ) {
            dismissAndPerform {
                menuBarManager.showMainWindowAndNavigate(to: "Settings")
            }
        }

        MenuBarRow(
            title: "Check for Updates",
            isEnabled: updaterViewModel.canCheckForUpdates
        ) {
            dismissAndPerform {
                updaterViewModel.checkForUpdates()
            }
        }

        MenuBarRow(title: "Quit VoiceInk") {
            dismissAndPerform {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    @ViewBuilder
    private var modeSection: some View {
        if modeManager.enabledConfigurations.isEmpty {
            MenuBarHintRow(title: "No modes available")
        } else {
            ForEach(modeManager.enabledConfigurations) { config in
                MenuBarChoiceRow(
                    title: config.name,
                    isSelected: modeManager.currentEffectiveConfiguration?.id == config.id
                ) {
                    dismissAndPerform {
                        modeManager.setActiveConfiguration(config)
                    }
                }
            }
        }

        MenuBarDivider()

        MenuBarChoiceRow(title: "Manage Modes", isSelected: nil) {
            dismissAndPerform {
                menuBarManager.showMainWindowAndNavigate(to: "Modes")
            }
        }

        MenuBarChoiceRow(title: "Manage Models", isSelected: nil) {
            dismissAndPerform {
                menuBarManager.showMainWindowAndNavigate(to: "AI Models")
            }
        }
    }

    @ViewBuilder
    private var audioInputSection: some View {
        if audioDeviceManager.availableDevices.isEmpty {
            MenuBarHintRow(title: "No devices available")
        } else {
            ForEach(audioDeviceManager.availableDevices, id: \.id) { device in
                MenuBarChoiceRow(
                    title: device.name,
                    isSelected: audioDeviceManager.getCurrentDevice() == device.id
                ) {
                    dismissAndPerform {
                        audioDeviceManager.selectDeviceAndSwitchToCustomMode(id: device.id)
                    }
                }
            }
        }
    }

    private var launchAtLoginRow: some View {
        HStack(spacing: 8) {
            Text("Launch at Login")
                .font(.system(size: 13))

            Spacer(minLength: 8)

            Toggle(
                "Launch at Login",
                isOn: Binding(
                    get: { launchAtLoginManager.isEnabled },
                    set: { launchAtLoginManager.setEnabled($0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(launchAtLoginManager.isUpdating)
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private func dismissAndPerform(_ action: () -> Void) {
        onDismiss()
        action()
    }
}

private struct MenuBarViewHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct MenuBarRow: View {
    let title: String
    var leadingSystemImage: String?
    var trailingSystemImage: String?
    var keyboardShortcut: KeyboardShortcut?
    var isEnabled: Bool = true
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let leadingSystemImage {
                    Image(systemName: leadingSystemImage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 18)
                }

                Text(title)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                if let trailingSystemImage {
                    Image(systemName: trailingSystemImage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.secondary)
                }
            }
            .foregroundStyle(isEnabled ? Color.primary : Color.secondary.opacity(0.6))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered && isEnabled ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .modifier(MenuBarKeyboardShortcut(shortcut: keyboardShortcut))
        .onHover { hovering in
            isHovered = hovering && isEnabled
        }
    }
}

private struct MenuBarChoiceRow: View {
    let title: String
    let isSelected: Bool?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(isSelected == true ? 1 : 0)
                    .frame(width: 12)

                Text(title)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.primary)
            .padding(.leading, 20)
            .padding(.trailing, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct MenuBarHintRow: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 13))
            .foregroundStyle(Color.secondary)
            .padding(.leading, 38)
            .padding(.trailing, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MenuBarDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
    }
}

private struct MenuBarKeyboardShortcut: ViewModifier {
    let shortcut: KeyboardShortcut?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let shortcut {
            content.keyboardShortcut(shortcut)
        } else {
            content
        }
    }
}
