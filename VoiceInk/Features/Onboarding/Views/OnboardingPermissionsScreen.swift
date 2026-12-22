import SwiftUI

struct OnboardingPermissionsScreen: View {
    let contentMaxWidth: CGFloat
    let isComplete: Bool
    let activePermission: OnboardingPermissionKind
    let hasRequestedScreenRecording: Bool
    let stepNumber: (OnboardingPermissionKind) -> Int
    let status: (OnboardingPermissionKind) -> OnboardingPermissionStatus
    let isLocked: (OnboardingPermissionKind) -> Bool
    let actionTitle: (OnboardingPermissionKind) -> String
    let onSelect: (OnboardingPermissionKind) -> Void
    let onAction: (OnboardingPermissionKind) -> Void
    let onRecheck: () -> Void
    let onContinue: () -> Void
    let engine: VoiceInkEngine
    let shortcuts: RecordingShortcutManager

    var body: some View {
        OnboardingStepScreen(
            stage: .permissions,
            contentMaxWidth: contentMaxWidth
        ) {
            permissionList
        } bottomBar: {
            OnboardingBottomBar(
                leadingTitle: "Recheck",
                primaryTitle: "Continue",
                isPrimaryEnabled: isComplete,
                onLeading: onRecheck,
                onPrimary: onContinue
            )
        }
    }

    private var permissionList: some View {
        VStack(spacing: 10) {
            ForEach(OnboardingPermissionKind.allCases) { permission in
                PermissionStepRow(
                    stepNumber: stepNumber(permission),
                    descriptor: permission.descriptor,
                    status: status(permission),
                    isActive: !isComplete && activePermission == permission,
                    isLocked: isLocked(permission),
                    guidance: permission == .accessibility ? ControlPermission.statusNote : nil,
                    actionTitle: actionTitle(permission),
                    onSelect: {
                        guard !isLocked(permission) else { return }
                        onSelect(permission)
                    },
                    onAction: {
                        onAction(permission)
                    }
                ) {
                    restartHint(for: permission)
                }
            }

            if let help = currentHelp {
                PermissionHelpButton(help: help)
                    .padding(.top, 6)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: currentHelp)
    }

    // The first permission still waiting, starting with the active one.
    private var currentHelp: OnboardingPermissionHelp? {
        let waiting = ([activePermission] + OnboardingPermissionKind.allCases)
            .first { !status($0).isGranted && !isLocked($0) }
        guard let waiting else { return nil }
        return OnboardingPermissionHelp.help(for: waiting, status: status(waiting))
    }

    @ViewBuilder
    private func restartHint(for permission: OnboardingPermissionKind) -> some View {
        switch permission {
        case .microphone:
            EmptyView()
        case .accessibility:
            if status(.accessibility).isGranted {
                AccessibilityRestartHint(engine: engine, shortcuts: shortcuts)
            }
        case .screenRecording:
            // A running process gets Screen Recording only after relaunch, and preflight cannot tell a pending grant from none.
            if hasRequestedScreenRecording && !isLocked(.screenRecording) && !status(.screenRecording).isGranted {
                PermissionRestartHint(message: "Restart VoiceInk after enabling Screen Recording.", engine: engine)
            }
        }
    }
}

private struct AccessibilityRestartHint: View {
    let engine: VoiceInkEngine
    @ObservedObject var shortcuts: RecordingShortcutManager

    var body: some View {
        if shortcuts.hotkeyAvailability == .needsRestart {
            PermissionRestartHint(message: LocalizedStringKey(shortcuts.hotkeyAvailability.message), engine: engine)
        }
    }
}

private struct PermissionRestartHint: View {
    let message: LocalizedStringKey
    let engine: VoiceInkEngine

    var body: some View {
        HStack(spacing: 8) {
            Text(message)
                .font(.system(size: 12))
                .foregroundColor(AppTheme.Text.muted)
                .fixedSize(horizontal: false, vertical: true)

            RestartVoiceInkButton(engine: engine)
                .font(.system(size: 12, weight: .semibold))
                .buttonStyle(.plain)
                .foregroundColor(AppTheme.Action.secondaryForeground)
        }
        .padding(.leading, 44)
    }
}

/// Opens step-by-step help for the permission that's still waiting.
private struct PermissionHelpButton: View {
    let help: OnboardingPermissionHelp
    @State private var isShowingHelp = false

    var body: some View {
        Button {
            isShowingHelp.toggle()
        } label: {
            Label(help.buttonTitle, appSymbol: "questionmark.circle")
        }
        .font(.system(size: 12, weight: .semibold))
        .controlSize(.large)
        .appGlassButtonStyle(.secondary)
        .popover(isPresented: $isShowingHelp, arrowEdge: .bottom) {
            PermissionHelpContent(help: help)
        }
        .onChange(of: help) { _, _ in
            isShowingHelp = false
        }
    }
}

private struct PermissionHelpContent: View {
    let help: OnboardingPermissionHelp

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(help.title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AppTheme.Text.primary)

            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(help.steps.enumerated()), id: \.offset) { index, step in
                    HStack(alignment: .top, spacing: 10) {
                        Text(verbatim: "\(index + 1)")
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(AppTheme.Text.primary)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(AppTheme.Surface.controlActive))

                        Text(step)
                            .font(.system(size: 12))
                            .foregroundColor(AppTheme.Text.primary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                }
            }

            if let fix = help.fix {
                Text(fix)
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.Status.error)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let note = help.note {
                Divider()

                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(AppTheme.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(width: 340, alignment: .leading)
    }
}
