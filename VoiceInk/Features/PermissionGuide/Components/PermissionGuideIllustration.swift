import SwiftUI

/// A small drawing of the System Settings control to look for.
struct PermissionGuideIllustration: View {
    let illustration: PermissionGuideInstruction.Illustration

    var body: some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous)
                    .fill(AppTheme.Surface.subtle)
            )
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        switch illustration {
        case .addButton:
            HStack(spacing: 14) {
                listButton("plus")
                    .foregroundStyle(AppTheme.Text.primary)
                    .highlightRing(margin: 3)
                listButton("minus")
                    .foregroundStyle(AppTheme.Text.muted)
            }
            .padding(.leading, 4)
        case .app:
            app
                .padding(.trailing, 4)
                .highlightRing(margin: 7)
                .padding(.leading, 4)
        case .appDetails:
            row {
                Image(systemName: "info.circle")
                    .font(.title3)
                    .foregroundStyle(AppTheme.Text.secondary)
                    .highlightRing(margin: 5)
            }
        case .appSwitch:
            row { onSwitch }
        case .reviewItem:
            HStack(spacing: 10) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(AppTheme.Text.secondary)
                VStack(alignment: .leading, spacing: 5) {
                    placeholderLine(width: 84)
                    placeholderLine(width: 60)
                }
                Spacer(minLength: 8)
                Text(verbatim: SystemSettingsLabel.confirmItem.text)
                    .font(.callout)
                    .foregroundStyle(AppTheme.Status.error)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: AppTheme.Radius.small, style: .continuous)
                            .fill(AppTheme.Surface.controlActive)
                    )
                // Not circled: in this step only the real Allow button is.
            }
        case .fullAccessSwitch:
            HStack(spacing: 10) {
                Text(verbatim: SystemSettingsLabel.controlEntireMac.text)
                    .font(.callout)
                    .foregroundStyle(AppTheme.Text.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                onSwitch
            }
        }
    }

    private var app: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 20, height: 20)
            Text(verbatim: Self.appName)
                .font(.callout)
                .foregroundStyle(AppTheme.Text.primary)
                .lineLimit(1)
        }
    }

    private func row(@ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 8) {
            app
            Spacer(minLength: 8)
            trailing()
        }
    }

    private var onSwitch: some View {
        Toggle(isOn: .constant(true)) { EmptyView() }
            .toggleStyle(.switch)
            .labelsHidden()
            .controlSize(.mini)
            .tint(AppTheme.Accent.primary)
            // The card's panel is never the active window, which would gray the switch out.
            .environment(\.controlActiveState, .key)
            .allowsHitTesting(false)
            .highlightRing(margin: 5)
    }

    private func listButton(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.body.weight(.medium))
            .frame(width: 20, height: 20)
    }

    private func placeholderLine(width: CGFloat) -> some View {
        Capsule()
            .fill(AppTheme.Surface.controlActive)
            .frame(width: width, height: 5)
    }

    // The name System Settings lists, which differs in development builds.
    private static let appName =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "VoiceInk"
}
