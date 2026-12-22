import SwiftUI

// One-time sheet offering existing Cohere Transcribe users the faster GPU version.
struct CohereMetalUpgradeSheet: View {
    @ObservedObject var coordinator: CohereMetalUpgradePromptCoordinator
    @ObservedObject private var manager = TranscribeCppModelManager.shared

    private let width: CGFloat = 400
    private let padding: CGFloat = 32

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 20) {
                hero

                VStack(spacing: 6) {
                    Text(title)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(AppTheme.Text.primary)
                        .accessibilityAddTraits(.isHeader)

                    Text(subtitle)
                        .font(.callout)
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineSpacing(2)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                switch coordinator.phase {
                case .offer:
                    benefits
                case .upgrading:
                    progress
                case .finished, .failed:
                    EmptyView()
                }
            }
            .padding(.top, padding)
            .padding(.bottom, 24)

            buttons
                .padding(.bottom, 24)
        }
        .padding(.horizontal, padding)
        .frame(width: width)
        .onExitCommand(perform: coordinator.dismiss)
        .animation(.easeInOut(duration: 0.2), value: coordinator.phase)
    }

    // MARK: - Hero

    private var hero: some View {
        icon
            .shadow(color: AppTheme.Shadow.lifted, radius: 10, y: 4)
            .overlay(alignment: .bottomTrailing) {
                if let badge {
                    Image(appSymbol: badge.symbol)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(badge.tint, in: Circle())
                        .overlay(Circle().stroke(AppTheme.Surface.window, lineWidth: 2.5))
                        .offset(x: 6, y: 6)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var icon: some View {
        if let model = coordinator.items.first?.model {
            ModelProviderIcon(model: model, size: 64)
        } else {
            Image(appSymbol: "waveform").font(.system(size: 40))
        }
    }

    private var badge: (symbol: String, tint: Color)? {
        switch coordinator.phase {
        case .offer, .upgrading: nil
        case .finished: ("checkmark", AppTheme.Status.positive)
        case .failed: ("exclamationmark.triangle", AppTheme.Status.warningStrong)
        }
    }

    // MARK: - Copy

    private var title: LocalizedStringKey {
        switch coordinator.phase {
        case .offer: "Cohere Transcribe just got faster"
        case .upgrading: "Getting the faster version"
        case .finished: "You're all set"
        case .failed: "The download didn't finish"
        }
    }

    private var subtitle: LocalizedStringKey {
        switch coordinator.phase {
        case .offer: "Your Mac is ready for a quicker version of \(coordinator.modelNames)."
        case .upgrading: "Keep using VoiceInk as usual. You'll get a notification when it's ready."
        case .finished: "Your dictations will now be faster."
        case .failed: "Check your internet connection and try again. You can also do this later in AI Models."
        }
    }

    // MARK: - Content

    private var benefits: some View {
        VStack(alignment: .leading, spacing: 14) {
            benefit("gauge.medium", title: "Faster results",
                    detail: "Your text is ready sooner after you stop speaking.")
            benefit("captions.bubble", title: "Smoother live text",
                    detail: "Words show up more quickly while you talk.")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.Surface.subtle, in: RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous))
    }

    private func benefit(_ symbol: String, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(appSymbol: symbol)
                .font(.title3)
                .foregroundStyle(AppTheme.Accent.primary)
                .frame(width: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(AppTheme.Text.primary)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.Text.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var progress: some View {
        let value = coordinator.progress
        return VStack(spacing: 8) {
            ProgressView(value: value)
                .progressViewStyle(.linear)
                .tint(AppTheme.Accent.primary)

            HStack {
                Text(coordinator.downloadSize)
                Spacer()
                Text(value, format: .percent.precision(.fractionLength(0)))
            }
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(AppTheme.Text.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Download progress"))
        .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
    }

    // MARK: - Buttons

    private var buttons: some View {
        VStack(spacing: 6) {
            switch coordinator.phase {
            case .offer:
                primaryButton("Upgrade", action: coordinator.upgrade)
                secondaryButton("Later")
            case .upgrading:
                primaryButton("Continue in Background", action: coordinator.dismiss)
            case .finished:
                primaryButton("Done", action: coordinator.dismiss)
            case .failed:
                primaryButton("Try Again", action: coordinator.upgrade)
                secondaryButton("Later")
            }
        }
    }

    private func primaryButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .frame(minWidth: width - padding * 2 - 24)
        }
        .glassButton(prominent: true, .large)
        .keyboardShortcut(.defaultAction)
    }

    private func secondaryButton(_ title: LocalizedStringKey) -> some View {
        Button(action: coordinator.dismiss) {
            Text(title)
                .font(.callout.weight(.medium))
                .foregroundStyle(AppTheme.Text.secondary)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
    }
}
