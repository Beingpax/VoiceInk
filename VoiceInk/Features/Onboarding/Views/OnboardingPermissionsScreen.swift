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
    let onQuit: () -> Void
    let onRecheck: () -> Void
    let onContinue: () -> Void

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
        VStack(spacing: 16) {
            permissionCard

            if let help = currentHelp {
                PermissionHelpButton(help: help)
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

    private var permissionCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(OnboardingPermissionKind.allCases.enumerated()), id: \.element) { index, permission in
                if index > 0 {
                    Divider()
                        .padding(.leading, 60)
                }

                PermissionStepRow(
                    stepNumber: stepNumber(permission),
                    descriptor: permission.descriptor,
                    status: status(permission),
                    isActive: !isComplete && activePermission == permission,
                    isLocked: isLocked(permission),
                    showsRestartHint: permission == .screenRecording && hasRequestedScreenRecording
                        && !status(.screenRecording).isGranted,
                    guidance: permission == .accessibility ? ControlPermission.statusNote : nil,
                    actionTitle: actionTitle(permission),
                    onSelect: {
                        guard !isLocked(permission) else { return }
                        onSelect(permission)
                    },
                    onAction: {
                        onAction(permission)
                    },
                    onQuit: onQuit
                )
            }
        }
        .appGroupedCard()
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
            Label(help.buttonTitle, systemImage: "questionmark.circle")
        }
        .glassSecondaryButton(.regular)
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
                            .font(.system(size: 12.5))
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
                    .font(.system(size: 11.5))
                    .foregroundColor(AppTheme.Text.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(width: 340, alignment: .leading)
    }
}
