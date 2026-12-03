import SwiftUI

struct LicenseManagementView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var licenseViewModel = LicenseViewModel.shared
    @State private var showingDeactivateConfirmation = false
    @State private var didCopyLicenseKey = false
    @State private var isShowingReportPanel = false
    @State private var licenseKeyDraft = ""
    @State private var heroWidth: CGFloat = 0
    @State private var revealSource: BlankCardSnapshot?
    @State private var revealGrowth: CGFloat = 1
    @State private var sealBounce = 0
    @State private var isPointerOverCard = false
    @State private var isTiltPaused = false
    @FocusState private var isKeyFieldFocused: Bool

    private let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"
    private let appBuild = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "Unknown"

    private var reportPanelAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.32)
    }

    private var reportPanelTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    private var cardTransition: AnyTransition {
        if revealSource != nil { return .identity }
        return reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity)
    }

    private var copyTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .modifier(active: SoftFocus(amount: 1), identity: SoftFocus(amount: 0))
                .animation(.smooth(duration: 0.6).delay(0.28)),
            removal: .opacity.animation(.easeOut(duration: 0.15))
        )
    }

    private var sectionTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 14)).animation(.smooth(duration: 0.6).delay(0.45)),
            removal: .opacity.animation(.easeOut(duration: 0.2))
        )
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    hero

                    if isLicensed {
                        licenseSection
                            .transition(sectionTransition)
                    }

                    resourcesSection

                    Text(String(format: String(localized: "Version %@ (%@)"), appVersion, appBuild))
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.Text.muted)
                        .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: 900, alignment: .topLeading)
                .animation(reduceMotion ? .default : .smooth(duration: 0.5), value: isLicensed)
                .padding(.horizontal, 40)
                .padding(.top, 34)
                .padding(.bottom, 36)
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if isShowingReportPanel {
                bottomReportDismissLayer
                    .zIndex(1)

                reportPanelSurface
                    .transition(reportPanelTransition)
                    .zIndex(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minWidth: 600, minHeight: 500)
        .confirmationDialog(
            "Deactivate License?",
            isPresented: $showingDeactivateConfirmation
        ) {
            Button("Deactivate License", role: .destructive) {
                Task { await licenseViewModel.deactivateLicense() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deactivates VoiceInk on this Mac and frees a device on your license.")
        }
        .onChange(of: isLicensed) { _, licensed in
            licenseKeyDraft = ""
            isKeyFieldFocused = false
            guard licensed, revealSource != nil else { return }
            withAnimation(.timingCurve(0.3, 0.6, 0.2, 1, duration: 0.8)) {
                revealGrowth = 1
            } completion: {
                revealSource = nil
                sealBounce += 1
            }
        }
        .onChange(of: licenseViewModel.isValidating) { _, isValidating in
            // A failed attempt leaves nothing to reveal.
            guard !isValidating, !isLicensed else { return }
            revealSource = nil
            revealGrowth = 1
        }
    }

    // MARK: - Hero

    /// The card shrinks in narrow windows so it always sits beside its copy.
    private var hero: some View {
        let width = heroWidth > 0 ? heroWidth : 860
        let spacing: CGFloat = width < 820 ? 36 : 48
        let fullWidth = ProCardMetrics.size.width
        let cardWidth = min(fullWidth, max(fullWidth * ProCardMetrics.minimumScale, (width - spacing) * 0.55))

        // Top-aligned so the card stays still while the copy beside it changes height.
        return HStack(alignment: .top, spacing: spacing) {
            card
                .environment(\.proCardScale, cardWidth / fullWidth)
                .onHover { isInside in
                    isPointerOverCard = isInside
                    // Tilt resumes once the cursor has left, so it only reacts to a fresh approach.
                    if !isInside {
                        isTiltPaused = false
                    }
                }
            // Old and new copy overlap while they cross over, instead of sitting side by side.
            ZStack(alignment: .topLeading) {
                heroCopy
                    .id(isLicensed)
                    .transition(copyTransition)
            }
            .frame(maxWidth: 400, alignment: .leading)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            heroWidth = newWidth
        }
        .animation(reduceMotion ? .default : .spring(response: 0.7, dampingFraction: 0.82), value: isLicensed)
    }

    /// Both cards share one stack, so the trial card stays put while the titanium card blooms in over it.
    private var card: some View {
        ZStack {
            if !isLicensed || revealSource != nil {
                trialCard
                    .transition(cardTransition)
            }

            if isLicensed {
                ProTitaniumCard(
                    maskedKey: maskedLicenseKey,
                    devices: devicesText,
                    version: "\(appVersion) (\(appBuild))",
                    didCopyKey: didCopyLicenseKey,
                    sealBounce: sealBounce,
                    isTiltEnabled: !isTiltPaused,
                    revealGrowth: revealGrowth,
                    onCopyKey: copyLicenseKey
                )
                .transition(cardTransition)
            }
        }
        .background(alignment: .bottom) { ProCardFloor() }
    }

    /// Frozen as it looked at the moment of activation while the titanium card covers it.
    private var trialCard: some View {
        let frozen = isLicensed ? revealSource : nil

        return ProBlankCard(
            licenseKey: frozen.map { Binding.constant($0.key) } ?? $licenseKeyDraft,
            isKeyFocused: $isKeyFieldFocused,
            isHighlighted: frozen != nil || licenseViewModel.isValidating,
            statusLabel: frozen?.statusLabel ?? cardStatusLabel,
            statusValue: frozen?.statusValue ?? cardStatusValue,
            trialDaysRemaining: frozen == nil ? trialDaysRemaining : frozen?.trialDaysRemaining,
            isValidating: frozen != nil || licenseViewModel.isValidating,
            onActivate: activateLicense
        )
        .allowsHitTesting(frozen == nil)
    }

    private var heroCopy: some View {
        VStack(alignment: .leading, spacing: 0) {
            heroTitle
                .font(.system(size: 50, weight: .black, design: .rounded))
                .tracking(-2.2)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .accessibilityAddTraits(.isHeader)

            Text(heroSubtitle)
                .font(.system(size: 15))
                .foregroundStyle(AppTheme.Text.secondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)

            VStack(alignment: .leading, spacing: 12) {
                ProBenefitRow("Lifetime access")
                ProBenefitRow("Free updates, forever")
                ProBenefitRow("Priority support")
            }
            .padding(.top, 24)

            if !isLicensed {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        buyButton
                        haveKeyButton
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        buyButton
                        haveKeyButton
                    }
                }
                .padding(.top, 28)
            }

            if let message = licenseViewModel.validationMessage, !licenseViewModel.validationSuccess {
                ValidationMessage(message: message)
                    .padding(.top, 14)
            }
        }
    }

    private var buyButton: some View {
        Button {
            licenseViewModel.openPurchaseLink()
        } label: {
            HStack(spacing: 7) {
                Text("Buy VoiceInk Pro")
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .bold))
            }
        }
        .buttonStyle(ProPillButtonStyle(kind: .primary))
    }

    private var haveKeyButton: some View {
        Button {
            isKeyFieldFocused = true
        } label: {
            Label("I have a key", systemImage: "key.fill")
        }
        .buttonStyle(ProPillButtonStyle(kind: .secondary))
    }

    private var heroTitle: Text {
        if isLicensed {
            return Text("Pro, for life.")
        }

        switch licenseViewModel.licenseState {
        case .trial(let daysRemaining):
            return Text("\(daysRemaining) days left.")
        case .trialExpired:
            return Text("Trial's over.")
        case .unlicensed, .licensed:
            return Text("Get VoiceInk Pro.")
        }
    }

    private var heroSubtitle: LocalizedStringKey {
        if isLicensed {
            return "Active on this Mac. Every future update is included."
        }
        if licenseViewModel.licenseState == .trialExpired {
            return "Get VoiceInk Pro to keep dictating. Your modes, dictionary and history are all still here."
        }
        return "One license keeps VoiceInk working on this Mac forever."
    }

    private var cardStatusLabel: LocalizedStringKey {
        licenseViewModel.licenseState == .licensed ? "License" : "Trial"
    }

    private var cardStatusValue: String {
        switch licenseViewModel.licenseState {
        case .trial(let daysRemaining):
            return String(localized: "\(daysRemaining) days left")
        case .trialExpired:
            return String(localized: "Ended")
        case .unlicensed:
            return String(localized: "Not started")
        case .licensed:
            // Licensed but not yet verified, such as while the Keychain is unavailable.
            return String(localized: "Unavailable")
        }
    }

    private var trialDaysRemaining: Int? {
        if case .trial(let daysRemaining) = licenseViewModel.licenseState {
            return daysRemaining
        }
        return nil
    }

    // MARK: - License

    private var licenseSection: some View {
        ProLicenseSection("License") {
            ProLicenseRow(systemImage: "key", title: "License Key") {
                HStack(spacing: 10) {
                    Text(maskedLicenseKey)
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .tracking(1)
                        .foregroundStyle(AppTheme.Text.primary)

                    Button(action: copyLicenseKey) {
                        if didCopyLicenseKey {
                            Label("Copied", systemImage: "checkmark")
                        } else {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                    }
                    .buttonStyle(ProPillButtonStyle(kind: .secondary, height: 26))
                    .help("Copy License Key")
                }
            }

            ProLicenseRow(systemImage: "laptopcomputer", title: "Devices") {
                Text(devicesText)
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.Text.secondary)
            }

            Button(action: openLicensePortal) {
                ProLicenseRow(systemImage: "person.crop.circle", title: "Manage License & Devices") {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppTheme.Text.muted)
                }
            }
            .buttonStyle(ProRowButtonStyle())

            Button {
                showingDeactivateConfirmation = true
            } label: {
                ProLicenseRow(systemImage: "power", title: "Deactivate This Mac", isDestructive: true) {
                    if licenseViewModel.isDeactivating {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
            .buttonStyle(ProRowButtonStyle())
            .disabled(licenseViewModel.isDeactivating)
        }
    }

    private var devicesText: String {
        let limit = licenseViewModel.activationsLimit
        return limit > 0 ? String(localized: "Up to \(limit) Macs") : String(localized: "Unlimited")
    }

    // MARK: - Resources

    private var resources: [ProResource] {
        [
            ProResource(
                title: "Recommended Models",
                subtitle: "Find the best transcription setup",
                systemImage: "sparkles"
            ) { openURL("https://tryvoiceink.com/recommended-models") },
            ProResource(
                title: "Documentation",
                subtitle: "Setup, features, and settings",
                systemImage: "book"
            ) { openURL("https://tryvoiceink.com/docs") },
            ProResource(
                title: "Videos & Guides",
                subtitle: "Walkthroughs and product updates",
                systemImage: "play.rectangle"
            ) { openURL("https://www.youtube.com/@tryvoiceink/videos") },
            isLicensed
                ? ProResource(
                    title: "Changelog",
                    subtitle: "Latest fixes and releases",
                    systemImage: "list.bullet.rectangle",
                    action: { openURL("https://github.com/Beingpax/VoiceInk/releases") }
                )
                : ProResource(
                    title: "Lost Key?",
                    subtitle: "Recover or manage your license",
                    systemImage: "key",
                    action: openLicensePortal
                ),
            ProResource(
                title: "Affiliate Program",
                subtitle: "Earn \(0.3.formatted(.percent.precision(.fractionLength(0)))) from referrals",
                systemImage: "link"
            ) { openURL("https://tryvoiceink.com/affiliate") },
            ProResource(
                title: "Report or Feedback",
                subtitle: "Send a note or join Discord",
                systemImage: "exclamationmark.bubble",
                opensExternally: false,
                action: showReportPanel
            ),
        ]
    }

    private var resourcesSection: some View {
        let items = resources
        let pairs = stride(from: 0, to: items.count, by: 2).map { Array(items[$0..<min($0 + 2, items.count)]) }

        return VStack(alignment: .leading, spacing: 9) {
            ProSectionHeader("Resources")

            VStack(spacing: 0) {
                ForEach(pairs.indices, id: \.self) { index in
                    if index > 0 {
                        Divider().opacity(0.55)
                    }

                    HStack(spacing: 0) {
                        ForEach(pairs[index].indices, id: \.self) { column in
                            if column > 0 {
                                Divider().opacity(0.55)
                            }
                            resourceButton(pairs[index][column])
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .appGroupedCard()
        }
    }

    private func resourceButton(_ resource: ProResource) -> some View {
        Button(action: resource.action) {
            ProLicenseRow(systemImage: resource.systemImage, title: resource.title, subtitle: resource.subtitle) {
                Image(systemName: resource.opensExternally ? "arrow.up.right" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.Text.muted)
            }
        }
        .buttonStyle(ProRowButtonStyle())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Report panel

    private var bottomReportDismissLayer: some View {
        Color.clear
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(perform: dismissReportPanel)
    }

    private var reportPanelSurface: some View {
        ReportFeedbackBottomPanel(
            onClose: dismissReportPanel,
            onEmail: {
                EmailSupport.openSupportEmail()
                dismissReportPanel()
            },
            onDiscord: {
                openURL("https://discord.gg/xryDy57nYD")
                dismissReportPanel()
            }
        )
        .onExitCommand(perform: dismissReportPanel)
    }

    private func showReportPanel() {
        withAnimation(reportPanelAnimation) {
            isShowingReportPanel = true
        }
    }

    private func dismissReportPanel() {
        withAnimation(reportPanelAnimation) {
            isShowingReportPanel = false
        }
    }

    // MARK: - State

    private var isLicensed: Bool {
        licenseViewModel.hasVerifiedLicense
    }

    private var maskedLicenseKey: String {
        let key = licenseViewModel.licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return "•••• •••• •••• ••••" }
        return "•••• •••• •••• \(key.suffix(4))"
    }

    // MARK: - Actions

    private func activateLicense() {
        // The new card appears under a cursor that clicked activate; it shouldn't tilt toward it.
        isTiltPaused = isPointerOverCard
        let hasKey = !licenseKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasKey && !reduceMotion && !licenseViewModel.isValidating {
            revealSource = BlankCardSnapshot(
                key: licenseKeyDraft,
                statusLabel: cardStatusLabel,
                statusValue: cardStatusValue,
                trialDaysRemaining: trialDaysRemaining
            )
            revealGrowth = 0
        }
        Task { await licenseViewModel.validateLicense(licenseKeyDraft) }
    }

    private func copyLicenseKey() {
        let key = licenseViewModel.licenseKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(key, forType: .string)
        CopyFeedback.flash($didCopyLicenseKey, showing: .snappy(duration: 0.22), hiding: .snappy(duration: 0.22))
    }

    private func openLicensePortal() {
        openURL("https://polar.sh/beingpax/portal/request")
    }

    private func openURL(_ urlString: String) {
        if let url = URL(string: urlString) {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Page parts

/// The trial card as it looked when the key was submitted.
private struct BlankCardSnapshot {
    let key: String
    let statusLabel: LocalizedStringKey
    let statusValue: String
    let trialDaysRemaining: Int?
}

/// Blurred, faded and slightly lowered at full amount.
private struct SoftFocus: ViewModifier {
    let amount: CGFloat

    func body(content: Content) -> some View {
        content
            .blur(radius: 10 * amount)
            .opacity(1 - amount)
            .offset(y: 12 * amount)
    }
}

private struct ProResource {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    let systemImage: String
    var opensExternally = true
    let action: () -> Void
}

struct ProPillButtonStyle: ButtonStyle {
    enum Kind {
        case primary
        case secondary
    }

    let kind: Kind
    var height: CGFloat = 46
    var fillsWidth = false

    @Environment(\.isEnabled) private var isEnabled

    private var isLarge: Bool { height > 40 }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: isLarge ? 15 : height < 30 ? 12 : 13, weight: .semibold))
            .foregroundStyle(kind == .primary ? AnyShapeStyle(ProLicenseStyle.buttonText) : AnyShapeStyle(AppTheme.Text.primary))
            .padding(.horizontal, isLarge ? 24 : height < 30 ? 10 : 16)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .frame(height: height)
            .background {
                switch kind {
                case .primary:
                    Capsule()
                        .fill(ProLicenseStyle.buttonFill)
                        .overlay(Capsule().strokeBorder(AppTheme.OnDark.fill, lineWidth: 1))
                        .shadow(color: ProLicenseStyle.buttonShadow, radius: 10, y: 8)
                case .secondary:
                    Capsule()
                        .fill(configuration.isPressed ? AppTheme.Surface.controlActive : AppTheme.Surface.subtle)
                        .overlay(Capsule().strokeBorder(AppTheme.Border.subtle, lineWidth: 1))
                }
            }
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.55)
            .brightness(kind == .primary && configuration.isPressed ? -0.06 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

private struct ProBenefitRow: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(AppTheme.Dashboard.ink)
                .frame(width: 24, height: 24)
                .background(Circle().fill(AppTheme.Dashboard.lime))
                .accessibilityHidden(true)

            Text(title)
                .font(.system(size: 15, weight: .semibold))
        }
    }
}

private struct ProSectionHeader: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(AppTheme.Text.secondary)
            .padding(.horizontal, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A titled grouped card; each child view becomes a row with an inset divider above it.
private struct ProLicenseSection<Content: View>: View {
    let title: LocalizedStringKey
    let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ProSectionHeader(title)

            VStack(spacing: 0) {
                Group(subviews: content) { rows in
                    ForEach(rows) { row in
                        row.overlay(alignment: .top) {
                            if row.id != rows.first?.id {
                                Divider()
                                    .opacity(0.55)
                                    .padding(.leading, 59)
                            }
                        }
                    }
                }
            }
            .appGroupedCard()
        }
    }
}

private struct ProLicenseRow<Trailing: View>: View {
    let systemImage: String
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey?
    let isDestructive: Bool
    let trailing: Trailing

    init(
        systemImage: String,
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey? = nil,
        isDestructive: Bool = false,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.systemImage = systemImage
        self.title = title
        self.subtitle = subtitle
        self.isDestructive = isDestructive
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 13) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isDestructive ? AppTheme.Status.error : AppTheme.Text.primary.opacity(0.85))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous)
                        .fill(AppTheme.Surface.subtle)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isDestructive ? AppTheme.Status.error : AppTheme.Text.primary)
                    .lineLimit(1)

                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.Text.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }

            Spacer(minLength: 12)

            trailing
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: subtitle == nil ? 52 : 60, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct ProRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ProRowButtonBody(configuration: configuration)
    }
}

private struct ProRowButtonBody: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .background(
                configuration.isPressed
                    ? AppTheme.Surface.controlActive
                    : isHovered ? AppTheme.Surface.subtle : .clear
            )
            .opacity(isEnabled ? 1 : 0.55)
            .onHover { isHovered = $0 }
    }
}

private struct ReportFeedbackBottomPanel: View {
    let onClose: () -> Void
    let onEmail: () -> Void
    let onDiscord: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 20) {
                VStack(spacing: 18) {
                    Text("Thank you for using VoiceInk")
                        .font(.system(size: 24, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(
                        "Have feedback, a bug report, or something that feels off? Send a note with system information by email, or join Discord for community discussion. Every report helps make VoiceInk more reliable and easier to use."
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 540)
                }

                Text("REACH OUT")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .tracking(0.6)

                HStack(spacing: 10) {
                    ReportPanelButton(
                        title: "Email Support",
                        systemImage: "envelope.fill",
                        iconColor: AppTheme.Text.secondary,
                        action: onEmail
                    )

                    ReportPanelButton(
                        title: "Join Discord",
                        systemImage: "bubble.left.and.bubble.right.fill",
                        iconColor: AppTheme.Text.secondary,
                        action: onDiscord
                    )
                }
                .frame(maxWidth: 380)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 26)
            .frame(maxWidth: .infinity)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close")
            .padding(.top, 10)
            .padding(.trailing, 16)
        }
        .frame(maxWidth: .infinity)
        .background(SidePanelBackground())
        .overlay(Rectangle().fill(AppTheme.Surface.controlActive).frame(height: 1), alignment: .top)
        .ignoresSafeArea(.container, edges: .bottom)
    }
}

private struct ReportPanelButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let iconColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(iconColor)
            }
        }
        .buttonStyle(ProPillButtonStyle(kind: .secondary, height: 34, fillsWidth: true))
    }
}

private struct ValidationMessage: View {
    let message: String

    var body: some View {
        Label {
            Text(message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .foregroundStyle(AppTheme.Status.error)
    }
}
