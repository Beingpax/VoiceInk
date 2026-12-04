import SwiftUI

struct PermissionStepRow: View {
    let stepNumber: Int
    let descriptor: OnboardingPermissionDescriptor
    let status: OnboardingPermissionStatus
    let isActive: Bool
    let isLocked: Bool
    let showsRestartHint: Bool
    var guidance: String? = nil
    let actionTitle: String
    let onSelect: () -> Void
    let onAction: () -> Void
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                stepNumberView

                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey(descriptor.title))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(AppTheme.Text.primary)

                    Text(LocalizedStringKey(descriptor.subtitle))
                        .font(.system(size: 12.5))
                        .foregroundColor(AppTheme.Text.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 10)

                if status.isGranted || isLocked {
                    statusBadge
                } else {
                    actionButton
                }
            }

            if isActive && !isLocked && !status.isGranted, let guidance {
                Text(guidance)
                    .font(.system(size: 12))
                    .foregroundColor(status == .limited ? AppTheme.Status.error : AppTheme.Text.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 44)
            }

            if isActive && !isLocked && showsRestartHint {
                restartHint
                    .padding(.leading, 44)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(isActive && !isLocked ? AppTheme.Surface.subtle : Color.clear)
        .opacity(isLocked ? 0.55 : 1)
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.2), value: isActive)
        .onTapGesture {
            guard !isLocked else { return }
            onSelect()
        }
    }

    @ViewBuilder
    private var stepNumberView: some View {
        if status.isGranted {
            OnboardingDoneMark(size: 30)
        } else {
            Text("\(stepNumber)")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(isActive && !isLocked ? AppTheme.Text.primary : AppTheme.Text.muted)
                .frame(width: 30, height: 30)
                .background(Circle().fill(AppTheme.Surface.controlActive))
                .overlay(
                    Circle()
                        .strokeBorder(AppTheme.Text.primary.opacity(0.7), lineWidth: 1.5)
                        .opacity(isActive && !isLocked ? 1 : 0)
                )
        }
    }

    private var actionButton: some View {
        Button(action: onAction) {
            Text(LocalizedStringKey(actionTitle))
        }
        .glassPrimaryButton(.regular)
    }

    @ViewBuilder
    private var statusBadge: some View {
        if isLocked {
            Label("Locked", systemImage: "lock.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppTheme.Text.muted)
        } else if status.isGranted {
            Text(LocalizedStringKey(status.label))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(AppTheme.Text.secondary)
        } else {
            Text(LocalizedStringKey(status.label))
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(statusTone)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(statusTone.opacity(0.12)))
        }
    }

    private var statusTone: Color {
        switch status {
        case .denied, .restricted, .limited:
            return AppTheme.Status.error
        default:
            return AppTheme.Text.secondary
        }
    }

    private var restartHint: some View {
        HStack(spacing: 8) {
            Text("Restart VoiceInk after enabling Screen Recording.")
                .font(.system(size: 12))
                .foregroundColor(AppTheme.Text.muted)
                .fixedSize(horizontal: false, vertical: true)

            Button("Quit") {
                onQuit()
            }
            .glassSecondaryButton(.small)
        }
    }
}
