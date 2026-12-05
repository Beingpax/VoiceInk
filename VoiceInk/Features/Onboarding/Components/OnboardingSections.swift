import SwiftUI

struct OnboardingBackground: View {
    var body: some View {
        VisualEffectView(
            material: .sidebar,
            blendingMode: .behindWindow
        )
        .overlay(AppTheme.Backdrop.chrome)
        .ignoresSafeArea()
    }
}

enum OnboardingLayout {
    static let chromeMaxWidth: CGFloat = 640
    static let horizontalPadding: CGFloat = 48
    static let headerTopPadding: CGFloat = 52
    static let bottomPadding: CGFloat = 28
}

struct OnboardingHeroHeader: View {
    let systemImage: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 18) {
            OnboardingSymbolTile(systemImage: systemImage)

            VStack(spacing: 10) {
                OnboardingTitleText(title)

                Text(LocalizedStringKey(subtitle))
                    .font(.system(size: 15))
                    .foregroundColor(AppTheme.Text.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The Pro page's headline type: heavy, rounded and tight.
struct OnboardingTitleText: View {
    let title: String
    var size: CGFloat = 34

    init(_ title: String, size: CGFloat = 34) {
        self.title = title
        self.size = size
    }

    var body: some View {
        Text(LocalizedStringKey(title))
            .font(.system(size: size, weight: .black, design: .rounded))
            .tracking(-size * 0.03)
            .foregroundColor(AppTheme.Text.primary)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The step's symbol on a soft rounded tile.
struct OnboardingSymbolTile: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(AppTheme.Text.primary)
            .frame(width: 58, height: 58)
            .background(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(AppTheme.Surface.controlActive)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(AppTheme.Border.subtle, lineWidth: 1)
            )
            .accessibilityHidden(true)
    }
}

struct OnboardingProgressBadge: View {
    let currentStep: Int
    let totalSteps: Int

    private var progress: Double {
        guard totalSteps > 0 else { return 0 }
        return Double(currentStep) / Double(totalSteps)
    }

    var body: some View {
        SegmentedProgressRing(
            totalSegments: totalSteps,
            filledSegments: currentStep,
            progress: progress
        )
    }
}

enum OnboardingBottomBarPlacement {
    case split
    case centered
}

struct OnboardingBottomBar: View {
    let leadingTitle: String?
    let primaryTitle: String
    let isPrimaryEnabled: Bool
    var placement: OnboardingBottomBarPlacement = .split
    let onLeading: (() -> Void)?
    let onPrimary: () -> Void

    @ViewBuilder
    var body: some View {
        switch placement {
        case .split:
            HStack(spacing: 0) {
                leadingSlot
                    .frame(maxWidth: .infinity, alignment: .leading)
                primaryButton
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        case .centered:
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                primaryButton
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var leadingSlot: some View {
        if let leadingTitle, let onLeading {
            OnboardingSecondaryButton(title: leadingTitle, action: onLeading)
        } else {
            Color.clear
                .frame(width: OnboardingButtonMetrics.minWidth, height: OnboardingButtonMetrics.height)
                .accessibilityHidden(true)
        }
    }

    private var primaryButton: some View {
        OnboardingPrimaryButton(title: primaryTitle, isEnabled: isPrimaryEnabled, action: onPrimary)
    }
}

/// A neutral check in a circle, for anything finished.
struct OnboardingDoneMark: View {
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: size * 0.42, weight: .heavy))
            .foregroundStyle(AppTheme.Text.primary)
            .frame(width: size, height: size)
            .background(Circle().fill(AppTheme.Surface.controlActive))
            .accessibilityHidden(true)
    }
}

enum OnboardingButtonMetrics {
    static let height: CGFloat = 42
    static let minWidth: CGFloat = 120
}

/// A step's main action, in the app's shared glass style.
struct OnboardingPrimaryButton: View {
    let title: String
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .frame(minWidth: OnboardingButtonMetrics.minWidth - 48)
        }
        .glassPrimaryButton(.large)
        .disabled(!isEnabled)
    }
}

struct OnboardingSecondaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .frame(minWidth: OnboardingButtonMetrics.minWidth - 32)
        }
        .glassSecondaryButton(.large)
    }
}

/// A quiet text button for choices like "Set It Up Later".
struct OnboardingTextButton: View {
    let title: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(isHovered ? AppTheme.Text.primary : AppTheme.Text.secondary)
                .lineLimit(1)
                .frame(minHeight: OnboardingButtonMetrics.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

struct OnboardingStepScreen<Content: View, BottomBar: View>: View {
    let systemImage: String
    let title: String
    let subtitle: String
    let contentMaxWidth: CGFloat
    let showsHeader: Bool
    let contentYOffset: CGFloat
    let content: Content
    let bottomBar: BottomBar

    init(
        stage: OnboardingStage,
        contentMaxWidth: CGFloat,
        showsHeader: Bool = true,
        contentYOffset: CGFloat = 0,
        @ViewBuilder content: () -> Content,
        @ViewBuilder bottomBar: () -> BottomBar
    ) {
        self.systemImage = stage.systemImage
        self.title = stage.title
        self.subtitle = stage.subtitle
        self.contentMaxWidth = contentMaxWidth
        self.showsHeader = showsHeader
        self.contentYOffset = contentYOffset
        self.content = content()
        self.bottomBar = bottomBar()
    }

    init(
        systemImage: String,
        title: String,
        subtitle: String,
        contentMaxWidth: CGFloat,
        showsHeader: Bool = true,
        contentYOffset: CGFloat = 0,
        @ViewBuilder content: () -> Content,
        @ViewBuilder bottomBar: () -> BottomBar
    ) {
        self.systemImage = systemImage
        self.title = title
        self.subtitle = subtitle
        self.contentMaxWidth = contentMaxWidth
        self.showsHeader = showsHeader
        self.contentYOffset = contentYOffset
        self.content = content()
        self.bottomBar = bottomBar()
    }

    var body: some View {
        if showsHeader {
            VStack(spacing: 0) {
                OnboardingHeroHeader(
                    systemImage: systemImage,
                    title: title,
                    subtitle: subtitle
                )
                .frame(maxWidth: OnboardingLayout.chromeMaxWidth)
                .padding(.top, OnboardingLayout.headerTopPadding)

                Spacer(minLength: 0)

                content
                    .frame(maxWidth: contentMaxWidth)
                    .offset(y: contentYOffset)

                Spacer(minLength: 0)

                bottomBar
                    .frame(maxWidth: OnboardingLayout.chromeMaxWidth)
                    .padding(.bottom, OnboardingLayout.bottomPadding)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, OnboardingLayout.horizontalPadding)
        } else {
            ZStack {
                content
                    .frame(maxWidth: contentMaxWidth)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .offset(y: contentYOffset)

                VStack(spacing: 0) {
                    Spacer(minLength: 0)

                    bottomBar
                        .frame(maxWidth: OnboardingLayout.chromeMaxWidth)
                }
                .padding(.bottom, OnboardingLayout.bottomPadding)
            }
            .padding(.horizontal, OnboardingLayout.horizontalPadding)
        }
    }
}

private struct SegmentedProgressRing: View {
    let totalSegments: Int
    let filledSegments: Int
    let progress: Double

    private let segmentGap: Double = 0.035
    private let lineWidth: CGFloat = 4

    var body: some View {
        ZStack {
            ForEach(0..<totalSegments, id: \.self) { index in
                Circle()
                    .trim(from: segmentStart(index), to: segmentEnd(index))
                    .stroke(
                        index < filledSegments ? AppTheme.Accent.primary : AppTheme.Surface.controlActive,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }

            Text(progress, format: .percent.precision(.fractionLength(0)))
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(AppTheme.Text.primary)
        }
        .frame(width: 46, height: 46)
    }

    private func segmentStart(_ index: Int) -> CGFloat {
        guard totalSegments > 0 else { return 0 }
        return CGFloat(Double(index) / Double(totalSegments) + segmentGap / 2)
    }

    private func segmentEnd(_ index: Int) -> CGFloat {
        guard totalSegments > 0 else { return 0 }
        return CGFloat(Double(index + 1) / Double(totalSegments) - segmentGap / 2)
    }
}
