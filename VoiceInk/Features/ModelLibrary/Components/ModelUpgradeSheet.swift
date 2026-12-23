import SwiftUI

struct ModelUpgradeSheet: View {
    @ObservedObject var coordinator: ModelUpgradePromptCoordinator
    // Observed for download progress.
    @ObservedObject private var transcribeCppManager = TranscribeCppModelManager.shared
    @ObservedObject private var refineMini = VoiceInkRefineService.mini
    @ObservedObject private var refineV1 = VoiceInkRefineService.v1

    private let padding: CGFloat = 32
    private let tileSize: CGFloat = 40
    private let rowInset: CGFloat = 16

    var body: some View {
        VStack(spacing: 0) {
            hero
                .padding(.top, 28)
                .padding(.bottom, 16)

            header
                .padding(.bottom, 20)

            modelList
                .padding(.bottom, 20)

            footer
                .padding(.bottom, 24)
        }
        .padding(.horizontal, padding)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) { glow }
        .animation(.easeInOut(duration: 0.25), value: coordinator.phase)
    }

    // MARK: - Hero

    private var glow: some View {
        RadialGradient(
            colors: [AppTheme.Accent.primary.opacity(0.14), .clear],
            center: .top, startRadius: 0, endRadius: 280
        )
        .frame(height: 280)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var hero: some View {
        ZStack {
            if let cohereIcon {
                CatalogIconTile(icon: cohereIcon, size: 54)
                    .rotationEffect(.degrees(-10))
                    .shadow(color: AppTheme.Shadow.soft, radius: 8, y: 4)
                    .offset(x: -37, y: 4)
            }
            CatalogIconTile(icon: .appIcon, size: 72)
                .shadow(color: AppTheme.Shadow.lifted, radius: 12, y: 6)
                .overlay(alignment: .bottomTrailing) { heroBadge }
                .offset(x: cohereIcon == nil ? 0 : 21)
        }
        .frame(height: 76)
        .accessibilityHidden(true)
    }

    private var cohereIcon: CatalogIcon? {
        coordinator.items.first { if case .cohere = $0 { true } else { false } }?.icon
    }

    private var heroBadge: some View {
        Image(systemName: badge.symbol)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 26, height: 26)
            .background(badge.tint, in: Circle())
            .overlay(Circle().stroke(AppTheme.Surface.window, lineWidth: 2.5))
            .offset(x: 7, y: 5)
    }

    private var badge: (symbol: String, tint: Color) {
        switch coordinator.phase {
        case .offer, .upgrading: ("arrow.up", AppTheme.Accent.primary)
        case .finished: ("checkmark", AppTheme.Status.positive)
        case .failed: ("exclamationmark", AppTheme.Status.warningStrong)
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.title.weight(.bold))
                .foregroundStyle(AppTheme.Text.primary)
                .accessibilityAddTraits(.isHeader)

            Text(subtitle)
                .font(.body)
                .foregroundStyle(AppTheme.Text.secondary)
                .lineSpacing(2)
                .frame(maxWidth: 430)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var title: LocalizedStringKey {
        switch coordinator.phase {
        case .offer: "Upgrade your models"
        case .upgrading: "Upgrading your models"
        case .finished: "You're all set"
        case .failed: "The download didn't finish"
        }
    }

    private var subtitle: LocalizedStringKey {
        switch coordinator.phase {
        case .offer: "Newer versions of your downloaded models are ready."
        case .upgrading: "Keep using VoiceInk as usual. You'll get a notification when it's ready."
        case .finished: "Your models are up to date"
        case .failed: "Check your internet connection and try again. You can also do this later in AI Models."
        }
    }

    // MARK: - Models

    private var modelList: some View {
        VStack(spacing: 0) {
            ForEach(coordinator.items) { item in
                if item.id != coordinator.items.first?.id {
                    Divider()
                        .padding(.leading, rowInset + tileSize + 12)
                }
                modelRow(item)
            }
        }
        .background(
            AppTheme.Surface.subtle, in: RoundedRectangle(cornerRadius: AppTheme.Radius.large, style: .continuous))
    }

    private func modelRow(_ item: ModelUpgrade) -> some View {
        HStack(spacing: 12) {
            CatalogIconTile(icon: item.icon, size: tileSize)

            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: item.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(AppTheme.Text.primary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    Image(systemName: "bolt.fill")
                        .font(.caption)
                        .foregroundStyle(AppTheme.Accent.primary)
                        .accessibilityHidden(true)
                    Text(verbatim: item.benefit)
                        .font(.callout)
                        .foregroundStyle(AppTheme.Text.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            rowStatus(item)
        }
        .padding(.horizontal, rowInset)
        .frame(minHeight: 60)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func rowStatus(_ item: ModelUpgrade) -> some View {
        if item.isInstalled {
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(AppTheme.Status.positive)
                .transition(.scale.combined(with: .opacity))
                .accessibilityLabel(Text("Done"))
        } else if item.isActive {
            HStack(spacing: 8) {
                Text(item.progress, format: .percent.precision(.fractionLength(0)))
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.Text.secondary)
                CatalogProgressRing(progress: item.progress)
                    .accessibilityHidden(true)
            }
        } else if coordinator.phase == .offer {
            Text(verbatim: item.sizeText)
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(AppTheme.Text.secondary)
        } else {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.title3)
                .foregroundStyle(AppTheme.Status.warningStrong)
                .accessibilityLabel(Text("Failed"))
        }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: 16) {
            if coordinator.phase == .offer {
                Text("\(coordinator.downloadSize) download")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.Text.secondary)
            } else if coordinator.phase == .upgrading {
                progress
            }
            buttons
        }
        .background(escapeShortcut)
    }

    private var escapeShortcut: some View {
        Button("Close", action: coordinator.dismiss)
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var progress: some View {
        let value = coordinator.progress
        return VStack(spacing: 8) {
            ProgressView(value: value)
                .progressViewStyle(.linear)
                .tint(AppTheme.Accent.primary)

            HStack {
                Text(verbatim: String(
                    format: String(localized: "%@ of %@"), coordinator.downloadedSize, coordinator.downloadSize))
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

    private var buttons: some View {
        HStack(spacing: 12) {
            switch coordinator.phase {
            case .offer:
                laterButton
                primaryButton(coordinator.items.count > 1 ? "Upgrade All" : "Upgrade", action: coordinator.upgrade)
            case .upgrading:
                primaryButton("Continue in Background", action: coordinator.dismiss)
            case .finished:
                primaryButton("Done", action: coordinator.dismiss)
            case .failed:
                laterButton
                primaryButton("Try Again", action: coordinator.upgrade)
            }
        }
    }

    private func primaryButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
        }
        .glassButton(prominent: true, .large)
        .keyboardShortcut(.defaultAction)
        .frame(maxWidth: 240)
    }

    private var laterButton: some View {
        Button(action: coordinator.dismiss) {
            Text("Later")
                .frame(maxWidth: .infinity)
        }
        .glassButton(prominent: false, .large)
        .frame(maxWidth: 240)
    }
}
