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
    @State private var selectedRowID: MenuBarRowID?
    @State private var typeSelectBuffer = ""
    @State private var lastTypeSelectDate = Date.distantPast

    init(
        onDismiss: @escaping () -> Void = {},
        onContentHeightChange: @escaping (CGFloat) -> Void = { _ in }
    ) {
        self.onDismiss = onDismiss
        self.onContentHeightChange = onContentHeightChange
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    if hasCompletedOnboardingV2 {
                        completedOnboardingMenu
                    } else {
                        onboardingMenu
                    }
                }
                .frame(width: MenuBarPanelLayout.contentWidth)
                .fixedSize(horizontal: false, vertical: true)
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: MenuBarViewHeightKey.self, value: proxy.size.height)
                    }
                )
            }
            .onPreferenceChange(MenuBarViewHeightKey.self) { height in
                onContentHeightChange(height + MenuBarPanelLayout.contentInsets * 2)
            }
            .onChange(of: selectedRowID) { _, newRowID in
                guard let newRowID else { return }
                withAnimation(.easeInOut(duration: 0.12)) {
                    proxy.scrollTo(newRowID, anchor: .center)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .menuBarPanelKeyDown)) { notification in
            handleKeyNavigation(notification)
        }
        .frame(width: MenuBarPanelLayout.contentWidth)
        .padding(MenuBarPanelLayout.contentInsets)
        .frame(width: MenuBarPanelLayout.width)
        .background(VisualEffectView(material: .popover, blendingMode: .behindWindow))
        .clipShape(RoundedRectangle(cornerRadius: MenuBarPanelLayout.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: MenuBarPanelLayout.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
    }

    @ViewBuilder
    private var onboardingMenu: some View {
        MenuBarRow(
            title: MenuBarStrings.completeOnboarding,
            isKeyboardHighlighted: selectedRowID == .completeOnboarding
        ) {
            activate(.completeOnboarding)
        }
        .id(MenuBarRowID.completeOnboarding)

        MenuBarDivider()

        MenuBarRow(
            title: MenuBarStrings.quitVoiceInk,
            isKeyboardHighlighted: selectedRowID == .quitVoiceInk
        ) {
            activate(.quitVoiceInk)
        }
        .id(MenuBarRowID.quitVoiceInk)
    }

    @ViewBuilder
    private var completedOnboardingMenu: some View {
        MenuBarRow(
            title: MenuBarStrings.toggleRecorder,
            isKeyboardHighlighted: selectedRowID == .toggleRecorder
        ) {
            activate(.toggleRecorder)
        }
        .id(MenuBarRowID.toggleRecorder)

        MenuBarDivider()

        MenuBarRow(
            title: modeSectionTitle,
            leadingSystemImage: "sparkles.square.fill.on.square",
            trailingSystemImage: "chevron.up.chevron.down",
            isKeyboardHighlighted: selectedRowID == .modeSection
        ) {
            activate(.modeSection)
        }
        .id(MenuBarRowID.modeSection)

        if isModeSectionExpanded {
            modeSection
        }

        MenuBarRow(
            title: MenuBarStrings.audioInput,
            leadingSystemImage: "mic.fill",
            trailingSystemImage: "chevron.up.chevron.down",
            isKeyboardHighlighted: selectedRowID == .audioSection
        ) {
            activate(.audioSection)
        }
        .id(MenuBarRowID.audioSection)

        if isAudioInputSectionExpanded {
            audioInputSection
        }

        MenuBarDivider()

        MenuBarRow(
            title: MenuBarStrings.retryLastTranscription,
            isKeyboardHighlighted: selectedRowID == .retryLastTranscription
        ) {
            activate(.retryLastTranscription)
        }
        .id(MenuBarRowID.retryLastTranscription)

        MenuBarRow(
            title: MenuBarStrings.copyLastTranscription,
            keyboardShortcut: KeyboardShortcut("c", modifiers: [.command, .shift]),
            isKeyboardHighlighted: selectedRowID == .copyLastTranscription
        ) {
            activate(.copyLastTranscription)
        }
        .id(MenuBarRowID.copyLastTranscription)

        MenuBarRow(
            title: MenuBarStrings.quickHistory,
            keyboardShortcut: KeyboardShortcut("h", modifiers: [.command, .shift]),
            isKeyboardHighlighted: selectedRowID == .quickHistory
        ) {
            activate(.quickHistory)
        }
        .id(MenuBarRowID.quickHistory)

        MenuBarRow(
            title: menuBarManager.isMenuBarOnly ? MenuBarStrings.showDockIcon : MenuBarStrings.hideDockIcon,
            keyboardShortcut: KeyboardShortcut("d", modifiers: [.command, .shift]),
            isKeyboardHighlighted: selectedRowID == .toggleDockIcon
        ) {
            activate(.toggleDockIcon)
        }
        .id(MenuBarRowID.toggleDockIcon)

        launchAtLoginRow
            .id(MenuBarRowID.launchAtLogin)

        MenuBarDivider()

        MenuBarRow(
            title: MenuBarStrings.settings,
            keyboardShortcut: KeyboardShortcut(",", modifiers: .command),
            isKeyboardHighlighted: selectedRowID == .settings
        ) {
            activate(.settings)
        }
        .id(MenuBarRowID.settings)

        MenuBarRow(
            title: MenuBarStrings.checkForUpdates,
            isEnabled: updaterViewModel.canCheckForUpdates,
            isKeyboardHighlighted: selectedRowID == .checkForUpdates
        ) {
            activate(.checkForUpdates)
        }
        .id(MenuBarRowID.checkForUpdates)

        MenuBarRow(
            title: MenuBarStrings.quitVoiceInk,
            isKeyboardHighlighted: selectedRowID == .quitVoiceInk
        ) {
            activate(.quitVoiceInk)
        }
        .id(MenuBarRowID.quitVoiceInk)
    }

    @ViewBuilder
    private var modeSection: some View {
        if modeManager.enabledConfigurations.isEmpty {
            MenuBarHintRow(title: MenuBarStrings.noModesAvailable)
        } else {
            ForEach(modeManager.enabledConfigurations) { config in
                MenuBarChoiceRow(
                    title: config.name,
                    isSelected: modeManager.currentEffectiveConfiguration?.id == config.id,
                    isKeyboardHighlighted: selectedRowID == .mode(AnyHashable(config.id))
                ) {
                    activate(.mode(AnyHashable(config.id)))
                }
                .id(MenuBarRowID.mode(AnyHashable(config.id)))
            }
        }

        MenuBarDivider()

        MenuBarChoiceRow(
            title: MenuBarStrings.manageModes,
            isSelected: nil,
            isKeyboardHighlighted: selectedRowID == .manageModes
        ) {
            activate(.manageModes)
        }
        .id(MenuBarRowID.manageModes)

        MenuBarChoiceRow(
            title: MenuBarStrings.manageModels,
            isSelected: nil,
            isKeyboardHighlighted: selectedRowID == .manageModels
        ) {
            activate(.manageModels)
        }
        .id(MenuBarRowID.manageModels)
    }

    @ViewBuilder
    private var audioInputSection: some View {
        if audioDeviceManager.availableDevices.isEmpty {
            MenuBarHintRow(title: MenuBarStrings.noDevicesAvailable)
        } else {
            ForEach(audioDeviceManager.availableDevices, id: \.id) { device in
                MenuBarChoiceRow(
                    title: device.name,
                    isSelected: audioDeviceManager.getCurrentDevice() == device.id,
                    isKeyboardHighlighted: selectedRowID == .audioDevice(AnyHashable(device.id))
                ) {
                    activate(.audioDevice(AnyHashable(device.id)))
                }
                .id(MenuBarRowID.audioDevice(AnyHashable(device.id)))
            }
        }
    }

    private var launchAtLoginRow: some View {
        Toggle(
            isOn: Binding(
                get: { launchAtLoginManager.isEnabled },
                set: { launchAtLoginManager.setEnabled($0) }
            )
        ) {
            Text(MenuBarStrings.launchAtLogin)
                .font(.system(size: 13))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(selectedRowID == .launchAtLogin ? Color.primary.opacity(0.08) : Color.clear)
        )
        .disabled(launchAtLoginManager.isUpdating)
    }

    // MARK: - Actions

    private var modeSectionTitle: String {
        String(
            format: String(localized: "Mode: %@"),
            modeManager.currentEffectiveConfiguration?.name ?? MenuBarStrings.none
        )
    }

    private func dismissAndPerform(_ action: () -> Void) {
        onDismiss()
        action()
    }

    private func toggleModeSection() {
        isModeSectionExpanded.toggle()
        selectedRowID = .modeSection
    }

    private func toggleAudioInputSection() {
        isAudioInputSectionExpanded.toggle()
        selectedRowID = .audioSection
    }

    private func activate(_ id: MenuBarRowID) {
        switch id {
        case .completeOnboarding:
            dismissAndPerform { menuBarManager.showMainWindow() }
        case .toggleRecorder:
            dismissAndPerform { recorderUIManager.handleToggleRecorderPanelNotification() }
        case .modeSection:
            toggleModeSection()
        case .mode(let configID):
            guard let config = modeManager.enabledConfigurations.first(where: { AnyHashable($0.id) == configID }) else {
                return
            }
            dismissAndPerform { modeManager.setActiveConfiguration(config) }
        case .manageModes:
            dismissAndPerform { menuBarManager.showMainWindowAndNavigate(to: "Modes") }
        case .manageModels:
            dismissAndPerform { menuBarManager.showMainWindowAndNavigate(to: "AI Models") }
        case .audioSection:
            toggleAudioInputSection()
        case .audioDevice(let deviceID):
            guard let device = audioDeviceManager.availableDevices.first(where: { AnyHashable($0.id) == deviceID }) else {
                return
            }
            dismissAndPerform {
                audioDeviceManager.selectDeviceAndSwitchToCustomMode(id: device.id)
            }
        case .retryLastTranscription:
            dismissAndPerform {
                LastTranscriptionService.retryLastTranscription(
                    from: engine.modelContext,
                    transcriptionModelManager: transcriptionModelManager,
                    serviceRegistry: engine.serviceRegistry,
                    enhancementService: enhancementService
                )
            }
        case .copyLastTranscription:
            dismissAndPerform {
                LastTranscriptionService.copyLastTranscription(from: engine.modelContext)
            }
        case .quickHistory:
            dismissAndPerform { menuBarManager.openQuickHistory() }
        case .toggleDockIcon:
            dismissAndPerform {
                let shouldShowMainWindow = menuBarManager.isMenuBarOnly
                menuBarManager.toggleMenuBarOnly()

                if shouldShowMainWindow {
                    menuBarManager.showMainWindow()
                }
            }
        case .launchAtLogin:
            launchAtLoginManager.setEnabled(!launchAtLoginManager.isEnabled)
        case .settings:
            dismissAndPerform { menuBarManager.showMainWindowAndNavigate(to: "Settings") }
        case .checkForUpdates:
            guard updaterViewModel.canCheckForUpdates else { return }
            dismissAndPerform { updaterViewModel.checkForUpdates() }
        case .quitVoiceInk:
            dismissAndPerform { NSApplication.shared.terminate(nil) }
        }
    }

    // MARK: - Keyboard navigation

    private var navigationItems: [MenuBarNavigationItem] {
        if !hasCompletedOnboardingV2 {
            return [
                MenuBarNavigationItem(
                    id: .completeOnboarding,
                    title: MenuBarStrings.completeOnboarding,
                    isEnabled: true
                ),
                MenuBarNavigationItem(
                    id: .quitVoiceInk,
                    title: MenuBarStrings.quitVoiceInk,
                    isEnabled: true
                ),
            ]
        }

        var items: [MenuBarNavigationItem] = [
            MenuBarNavigationItem(
                id: .toggleRecorder,
                title: MenuBarStrings.toggleRecorder,
                isEnabled: true
            ),
            MenuBarNavigationItem(
                id: .modeSection,
                title: modeSectionTitle,
                isEnabled: true
            ),
        ]

        if isModeSectionExpanded {
            for config in modeManager.enabledConfigurations {
                items.append(
                    MenuBarNavigationItem(
                        id: .mode(AnyHashable(config.id)),
                        title: config.name,
                        isEnabled: true
                    )
                )
            }

            items.append(
                MenuBarNavigationItem(
                    id: .manageModes,
                    title: MenuBarStrings.manageModes,
                    isEnabled: true
                )
            )
            items.append(
                MenuBarNavigationItem(
                    id: .manageModels,
                    title: MenuBarStrings.manageModels,
                    isEnabled: true
                )
            )
        }

        items.append(
            MenuBarNavigationItem(
                id: .audioSection,
                title: MenuBarStrings.audioInput,
                isEnabled: true
            )
        )

        if isAudioInputSectionExpanded {
            for device in audioDeviceManager.availableDevices {
                items.append(
                    MenuBarNavigationItem(
                        id: .audioDevice(AnyHashable(device.id)),
                        title: device.name,
                        isEnabled: true
                    )
                )
            }
        }

        items.append(
            MenuBarNavigationItem(
                id: .retryLastTranscription,
                title: MenuBarStrings.retryLastTranscription,
                isEnabled: true
            )
        )
        items.append(
            MenuBarNavigationItem(
                id: .copyLastTranscription,
                title: MenuBarStrings.copyLastTranscription,
                isEnabled: true
            )
        )
        items.append(
            MenuBarNavigationItem(
                id: .quickHistory,
                title: MenuBarStrings.quickHistory,
                isEnabled: true
            )
        )
        items.append(
            MenuBarNavigationItem(
                id: .toggleDockIcon,
                title: menuBarManager.isMenuBarOnly ? MenuBarStrings.showDockIcon : MenuBarStrings.hideDockIcon,
                isEnabled: true
            )
        )
        items.append(
            MenuBarNavigationItem(
                id: .launchAtLogin,
                title: MenuBarStrings.launchAtLogin,
                isEnabled: !launchAtLoginManager.isUpdating
            )
        )
        items.append(
            MenuBarNavigationItem(
                id: .settings,
                title: MenuBarStrings.settings,
                isEnabled: true
            )
        )
        items.append(
            MenuBarNavigationItem(
                id: .checkForUpdates,
                title: MenuBarStrings.checkForUpdates,
                isEnabled: updaterViewModel.canCheckForUpdates
            )
        )
        items.append(
            MenuBarNavigationItem(
                id: .quitVoiceInk,
                title: MenuBarStrings.quitVoiceInk,
                isEnabled: true
            )
        )

        return items
    }

    private func handleKeyNavigation(_ notification: Notification) {
        guard let action = notification.userInfo?["action"] as? String else { return }

        let items = navigationItems.filter(\.isEnabled)
        guard !items.isEmpty else { return }

        switch action {
        case "down":
            moveSelection(in: items, by: 1)
        case "up":
            moveSelection(in: items, by: -1)
        case "return":
            guard let selectedRowID, items.contains(where: { $0.id == selectedRowID }) else { return }
            activate(selectedRowID)
        case "character":
            guard let character = (notification.userInfo?["characters"] as? String)?.first else { return }
            selectItem(startingWith: character, in: items)
        default:
            break
        }
    }

    private func moveSelection(in items: [MenuBarNavigationItem], by offset: Int) {
        let currentSelection = normalizedSelection(in: items)
        guard let currentSelection,
            let currentIndex = items.firstIndex(where: { $0.id == currentSelection })
        else {
            selectedRowID = offset >= 0 ? items.first?.id : items.last?.id
            return
        }

        let newIndex = min(max(currentIndex + offset, 0), items.count - 1)
        selectedRowID = items[newIndex].id
    }

    /// Keeps a collapsed section's child selection anchored on the section header.
    private func normalizedSelection(in items: [MenuBarNavigationItem]) -> MenuBarRowID? {
        guard let selectedRowID else { return nil }

        if items.contains(where: { $0.id == selectedRowID }) {
            return selectedRowID
        }

        switch selectedRowID {
        case .mode:
            return items.contains(where: { $0.id == .modeSection }) ? .modeSection : nil
        case .audioDevice:
            return items.contains(where: { $0.id == .audioSection }) ? .audioSection : nil
        default:
            return nil
        }
    }

    private func selectItem(startingWith character: Character, in items: [MenuBarNavigationItem]) {
        let now = Date()
        if now.timeIntervalSince(lastTypeSelectDate) > 1.0 {
            typeSelectBuffer = ""
        }
        lastTypeSelectDate = now
        typeSelectBuffer.append(character)

        let currentIndex = selectedRowID.flatMap { id in
            items.firstIndex(where: { $0.id == id })
        }

        if let match = itemMatching(prefix: typeSelectBuffer, in: items, from: currentIndex ?? 0) {
            selectedRowID = match.id
            return
        }

        // A new word started: search from the row after the current selection.
        typeSelectBuffer = String(character)
        let startIndex = currentIndex.map { ($0 + 1) % items.count } ?? 0
        if let match = itemMatching(prefix: typeSelectBuffer, in: items, from: startIndex) {
            selectedRowID = match.id
        }
    }

    private func itemMatching(
        prefix: String,
        in items: [MenuBarNavigationItem],
        from startIndex: Int
    ) -> MenuBarNavigationItem? {
        let query = prefix.lowercased()
        guard !query.isEmpty else { return nil }

        for offset in 0..<items.count {
            let item = items[(startIndex + offset) % items.count]
            if item.title.lowercased().hasPrefix(query) {
                return item
            }
        }

        return nil
    }
}

private enum MenuBarRowID: Hashable {
    case completeOnboarding
    case toggleRecorder
    case modeSection
    case mode(AnyHashable)
    case manageModes
    case manageModels
    case audioSection
    case audioDevice(AnyHashable)
    case retryLastTranscription
    case copyLastTranscription
    case quickHistory
    case toggleDockIcon
    case launchAtLogin
    case settings
    case checkForUpdates
    case quitVoiceInk
}

private struct MenuBarNavigationItem {
    let id: MenuBarRowID
    let title: String
    let isEnabled: Bool
}

private enum MenuBarStrings {
    static var completeOnboarding: String { String(localized: "Complete Onboarding") }
    static var toggleRecorder: String { String(localized: "Toggle Recorder") }
    static var none: String { String(localized: "None") }
    static var noModesAvailable: String { String(localized: "No modes available") }
    static var manageModes: String { String(localized: "Manage Modes") }
    static var manageModels: String { String(localized: "Manage Models") }
    static var audioInput: String { String(localized: "Audio Input") }
    static var noDevicesAvailable: String { String(localized: "No devices available") }
    static var retryLastTranscription: String { String(localized: "Retry Last Transcription") }
    static var copyLastTranscription: String { String(localized: "Copy Last Transcription") }
    static var quickHistory: String { String(localized: "Quick History") }
    static var showDockIcon: String { String(localized: "Show Dock Icon") }
    static var hideDockIcon: String { String(localized: "Hide Dock Icon") }
    static var launchAtLogin: String { String(localized: "Launch at Login") }
    static var settings: String { String(localized: "Settings") }
    static var checkForUpdates: String { String(localized: "Check for Updates") }
    static var quitVoiceInk: String { String(localized: "Quit VoiceInk") }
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
    var isKeyboardHighlighted: Bool = false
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
                    .fill((isHovered || isKeyboardHighlighted) && isEnabled ? Color.primary.opacity(0.08) : Color.clear)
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
    var isKeyboardHighlighted: Bool = false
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
                    .fill(isHovered || isKeyboardHighlighted ? Color.primary.opacity(0.08) : Color.clear)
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
