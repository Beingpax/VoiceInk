import AppKit
import Foundation
import SwiftData
import SwiftUI

struct DashboardContent: View {
    private static let fallbackDisplayName = String(localized: "there")
    // Large Title's size, used to measure the name field.
    private static let displayNameFontSize: CGFloat = 26
    private static let displayNameFontWeight: NSFont.Weight = .bold
    private static let displayNameMinWidth: CGFloat = 72
    private static let displayNameMaxWidth: CGFloat = 280
    private static let displayNameHorizontalPadding: CGFloat = 8
    // Bigger histories wait longer to batch back-to-back sessions.
    private static let largeStatsHistoryMetricCount = 2_000
    private static let statsRefreshDebounceNanoseconds: UInt64 = 750_000_000
    private static let largeStatsRefreshDebounceNanoseconds: UInt64 = 2_500_000_000
    /// Insights stays locked until this much has been recorded.
    private static let insightsUnlockDuration: TimeInterval = 30 * 60
    let modelContext: ModelContext
    let licenseState: LicenseViewModel.LicenseState
    let onAddLicenseKey: () -> Void

    @State private var statsSummary: DashboardStatsSummary = .empty
    @State private var hasLoadedStatsSnapshot: Bool = false
    /// Loads stats in the background. Not observed, so its bookkeeping never redraws this view.
    @State private var statsRefresher = DashboardStatsRefresher()
    @State private var isModelPerformancePanelPresented = false
    @State private var isModelUsagePanelPresented = false
    @State private var isInsightsViewPresented = false
    /// Home and Insights share one scroll view, so switching between them starts back at the top.
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var selectedInsightPeriod: DashboardInsightPeriod = .allTime
    @State private var controlPermissionStatus = ControlPermission.status
    @ObservedObject private var modeManager = ModeManager.shared
    @ObservedObject private var starPrompt = GitHubStarPromptCoordinator.shared
    @State private var isSystemInfoCopied = false
    @State private var isEditingDisplayName = false
    @State private var displayNameDraft = ""
    @AppStorage("dashboardDisplayName") private var dashboardDisplayName: String = ""
    @AppStorage(AutoLearnSettings.isEnabledKey) private var isAutoLearnEnabled = true
    @AppStorage(AutoLearnSettings.hasFailureKey) private var hasAutoLearnFailure = false
    @FocusState private var isNameFieldFocused: Bool
    @State private var isWindowVisible = false
    @Query(Self.recentTranscriptionsDescriptor()) private var recentTranscriptionCandidates: [Transcription]
    /// A recording opened from Recent Transcripts, shown in the History detail sheet.
    @State private var detailTranscription: Transcription?
    @State private var yearInReview: Int?

    private static func recentTranscriptionsDescriptor() -> FetchDescriptor<Transcription> {
        var descriptor = FetchDescriptor<Transcription>(
            sortBy: [SortDescriptor(\Transcription.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 25
        return descriptor
    }

    init(
        modelContext: ModelContext,
        licenseState: LicenseViewModel.LicenseState,
        onAddLicenseKey: @escaping () -> Void
    ) {
        self.modelContext = modelContext
        self.licenseState = licenseState
        self.onAddLicenseKey = onAddLicenseKey

        let cachedSummary = DashboardStatsCache.shared.currentSummary()
        _statsSummary = State(initialValue: cachedSummary ?? .empty)
        _hasLoadedStatsSnapshot = State(initialValue: cachedSummary != nil)
    }

    var body: some View {
        GeometryReader { geometry in
            let contentWidth = DashboardLayout.contentWidth(for: geometry.size.width)

            ScrollView {
                Group {
                    if isInsightsViewPresented && canViewInsights {
                        dashboardInsightsView(width: contentWidth)
                    } else {
                        dashboardMainContent(availableWidth: contentWidth)
                    }
                }
                .frame(width: contentWidth, alignment: .top)
                .frame(
                    minHeight: max(0, geometry.size.height - DashboardLayout.contentBottomOffset),
                    alignment: .top
                )
                .padding(.vertical, DashboardLayout.pageVerticalPadding)
                .padding(.horizontal, DashboardLayout.pageHorizontalPadding)
                // Centred once the page reaches its widest; the scroll area still spans the window.
                .frame(maxWidth: .infinity)
            }
            .scrollPosition($scrollPosition)
        }
        .centeredSheet(item: detailTranscription, onDismiss: { detailTranscription = nil }) { transcription in
            HistoryJournalDetailView(
                transcription: transcription,
                onClose: { detailTranscription = nil },
                onNewer: adjacentRecentTranscript(to: transcription, offset: -1),
                onOlder: adjacentRecentTranscript(to: transcription, offset: 1),
                onTranscriptionUpdated: { updated in
                    guard detailTranscription?.id == transcription.id else { return }
                    detailTranscription = updated
                }
            )
        }
        .task {
            refreshStats()
        }
        .onChange(of: statsSummary.allTimeDailyActivity, initial: true) { _, dailyActivity in
            yearInReview = YearInReviewAvailability.year(dailyActivity: dailyActivity)
        }
        .onAppear {
            refreshAccessibilityStatus()
        }
        .background(DashboardWindowVisibilityReader(isVisible: $isWindowVisible))
        .onReceive(LifecycleObserver.shared.publisher(for: .applicationDidBecomeActive)) { _ in
            refreshAccessibilityStatus()
            if isWindowVisible {
                refreshStats()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .sessionMetricsDidChange)) { _ in
            // Reload only when visible; a hidden window reloads once shown.
            if isWindowVisible {
                refreshStats(debounce: statsRefreshDebounce)
            }
        }
        .onChange(of: isWindowVisible) { _, isVisible in
            guard isVisible else { return }
            refreshStats()
        }
        .onDisappear {
            statsRefresher.stop()
        }
        .sidePanel(isPresented: $isModelPerformancePanelPresented) {
            SpeedExplorerPanel(
                performance: selectedModelPerformance,
                usage: selectedModelUsage,
                colors: selectedModelColors
            ) {
                isModelPerformancePanelPresented = false
            }
        }
        .sidePanel(isPresented: $isModelUsagePanelPresented) {
            RingExplorerPanel(
                usage: selectedModelUsage,
                colors: selectedModelColors
            ) {
                isModelUsagePanelPresented = false
            }
        }
    }

    private func dashboardMainContent(availableWidth: CGFloat) -> some View {
        let home = DashboardHomeModel(summary: statsSummary)
        let details = DashboardHomeDetails(summary: statsSummary)

        return VStack(alignment: .leading, spacing: DashboardLayout.sectionSpacing) {
            if licenseState != .licensed {
                DashboardTrialStrip(licenseState: licenseState, onEnterKey: onAddLicenseKey)
            }

            HStack(alignment: .center, spacing: 20) {
                greetingHeader(subtitle: headerSubtitle(home: home, details: details))

                if let yearInReview {
                    YearInReviewButton(year: yearInReview, container: modelContext.container)
                }
            }

            if hasAutoLearnFailure, isAutoLearnEnabled {
                Button {
                    MainWindowNavigation.shared.openDictionarySettings()
                } label: {
                    Label("Auto-Learn needs attention. Open Dictionary Settings.", systemImage: "exclamationmark.triangle")
                }
                .buttonStyle(.link)
            }

            if controlPermissionStatus != .granted {
                nameEditorDismissArea {
                    accessibilityReminder
                }
            }

            if !modeManager.hasEnabledConfiguration {
                nameEditorDismissArea {
                    DashboardNoModesReminder(onOpenModes: ModeSetupNavigator.openModesSettings)
                }
            }

            // The hero and the tiles form one bento, so they share the tiles' gap.
            VStack(alignment: .leading, spacing: DashboardHomeGrid.gap) {
                nameEditorDismissArea {
                    heroSection
                }

                // Faded outlines while stats load, and until enough has been recorded.
                if hasLoadedStatsSnapshot, !isStatsLocked {
                    DashboardHomeGrid(
                        model: home,
                        details: details,
                        width: availableWidth
                    )
                } else {
                    DashboardHomeSkeleton(width: availableWidth)
                }
            }

            let recent = recentDashboardTranscriptions
            if !recent.isEmpty {
                DashboardRecentTranscripts(
                    transcriptions: recent,
                    onOpen: { detailTranscription = $0 },
                    onViewAll: { MainWindowNavigation.shared.navigate(to: .history) }
                )
                .padding(.top, 6)
            }

            Spacer(minLength: DashboardLayout.footerTopSpacing)

            nameEditorDismissArea {
                HStack {
                    Spacer()
                    footerActionsView
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(width: availableWidth, alignment: .topLeading)
    }

    // MARK: - Recent Transcripts

    private var recentDashboardTranscriptions: [Transcription] {
        // In menu bar mode the window stays alive while hidden and this query re-runs after every save,
        // so it's only read while the window is visible.
        guard isWindowVisible else { return [] }
        return Array(recentTranscriptionCandidates.filter(Self.isShownInRecent).prefix(5))
    }

    /// Failed, canceled and empty recordings stay in History only.
    private static func isShownInRecent(_ transcription: Transcription) -> Bool {
        let state = transcription.historyEntryState
        guard state != .failed, state != .canceled else { return false }
        return !transcription.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Moves the open sheet to the newer (-1) or older (+1) recent recording, or nil at the ends.
    private func adjacentRecentTranscript(to transcription: Transcription, offset: Int) -> (() -> Void)? {
        let recent = recentDashboardTranscriptions
        guard let index = recent.firstIndex(where: { $0.id == transcription.id }),
              recent.indices.contains(index + offset)
        else { return nil }
        let target = recent[index + offset]
        return { detailTranscription = target }
    }

    private var selectedModelPerformance: [ModelPerformanceSummary] {
        statsSummary.modelPerformance(for: selectedInsightPeriod)
    }

    private var selectedModelUsage: ModelUsageSummary {
        statsSummary.modelUsage(for: selectedInsightPeriod)
    }

    /// Same colors as the cards, so a model keeps its color in the panels.
    private var selectedModelColors: InsightModelColors {
        InsightModelColors(usage: selectedModelUsage, performance: selectedModelPerformance)
    }

    /// The tiles, the hero and Insights stay locked until enough has been recorded.
    private var isStatsLocked: Bool {
        hasLoadedStatsSnapshot && statsSummary.totalDuration < Self.insightsUnlockDuration
    }

    private var canViewInsights: Bool {
        hasLoadedStatsSnapshot && !isStatsLocked
    }

    // MARK: - Hero

    private var heroSection: some View {
        DashboardHeroCard(
            isLocked: shouldShowLockedInsightsState,
            headline: momentumHeadline,
            subtext: momentumSubtext,
            actionTitle: insightsActionTitle,
            actionIcon: insightsActionIcon,
            canViewInsights: canViewInsights,
            actionHelp: insightsActionHelp,
            actionAccessibilityLabel: insightsActionAccessibilityLabel,
            onViewInsights: openInsightsIfAvailable
        )
    }

    private var shouldShowLockedInsightsState: Bool {
        hasLoadedStatsSnapshot && !canViewInsights
    }

    private var insightsActionTitle: LocalizedStringKey {
        canViewInsights ? "View Insights" : "Insights Locked"
    }

    private var insightsActionIcon: String {
        canViewInsights ? "chart.line.uptrend.xyaxis" : "lock.fill"
    }

    private var insightsActionHelp: String {
        if canViewInsights {
            return String(localized: "View dashboard insights")
        }

        return String(localized: "Continue using VoiceInk to unlock these stats.")
    }

    private var insightsActionAccessibilityLabel: String {
        canViewInsights ? String(localized: "View Insights") : String(localized: "Insights Locked")
    }

    private var momentumHeadline: DashboardHeroHeadline {
        guard hasLoadedStatsSnapshot else {
            return .calculatingProgress
        }

        guard statsSummary.totalCount > 0 else {
            return .startRecordingProgress
        }

        return .savedTime(Formatters.formattedSavedTime(
            DashboardTimeSaving.timeSaved(words: statsSummary.totalWords, duration: statsSummary.totalDuration)
        ))
    }

    private var momentumSubtext: String {
        guard hasLoadedStatsSnapshot else {
            return String(localized: "Your word count and benchmark will appear here.")
        }

        guard statsSummary.totalCount > 0 else {
            return String(localized: "Your first milestone appears after one session.")
        }

        return DashboardProgressBenchmark.text(for: statsSummary.totalWords)
    }

    private var statsRefreshDebounce: UInt64 {
        statsSummary.totalCount < Self.largeStatsHistoryMetricCount
            ? Self.statsRefreshDebounceNanoseconds
            : Self.largeStatsRefreshDebounceNanoseconds
    }

    private var accessibilityReminder: some View {
        DashboardAccessibilityReminder(
            status: controlPermissionStatus,
            onOpenSettings: { PermissionGuideController.shared.start(for: .accessibility) }
        )
    }

    // Main's header: the greeting with an editable name, then a line about this week's momentum.
    private func greetingHeader(subtitle: String) -> some View {
        let parts = greetingParts

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Group {
                    Text(verbatim: greetingEmoji)
                        .padding(.trailing, 8)
                        .accessibilityHidden(true)

                    greetingFragment(parts.before)

                    displayNameView

                    greetingFragment(parts.after)
                }
                .font(displayNameFont)
                .tracking(-0.6)
                .lineLimit(1)
                .minimumScaleFactor(0.72)

                dismissingSpacer
            }
            .accessibilityAddTraits(.isHeader)

            Text(subtitle)
                .font(.body.weight(.medium))
                .foregroundStyle(AppTheme.Text.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: dismissDisplayNameEditorIfNeeded)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let nameMarker = "\u{FFFC}"
    private static let greetingGap: CGFloat = 6

    /// The text before and after the name, from one template so translators control order and punctuation.
    private var greetingParts: (before: String, after: String) {
        let line = String(
            localized: "\(greetingText), \(Self.nameMarker).",
            comment: "Dashboard greeting, such as “Good evening, Anna.” The first %@ is the greeting, the second is the person's name, which they can click to edit."
        )
        let parts = line.components(separatedBy: Self.nameMarker)
        guard parts.count == 2 else { return (line, "") }
        return (parts[0], parts[1])
    }

    /// Spaces at either end become fixed gaps, so the name editor keeps the same spacing.
    @ViewBuilder
    private func greetingFragment(_ text: String) -> some View {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            Text(verbatim: trimmed)
                .foregroundStyle(AppTheme.Text.primary)
                .padding(.leading, text.first?.isWhitespace == true ? Self.greetingGap : 0)
                .padding(.trailing, text.last?.isWhitespace == true ? Self.greetingGap : 0)
                .onTapGesture(perform: dismissDisplayNameEditorIfNeeded)
        }
    }

    private func headerSubtitle(home: DashboardHomeModel, details: DashboardHomeDetails) -> String {
        guard hasLoadedStatsSnapshot else {
            return String(localized: "Pulling together your VoiceInk activity.")
        }
        return DashboardMomentum.line(home: home, details: details)
    }

    @ViewBuilder
    private var displayNameView: some View {
        if isEditingDisplayName {
            TextField("your name", text: displayNameBinding)
                .textFieldStyle(.plain)
                .font(displayNameFont)
                .foregroundStyle(AppTheme.Text.primary)
                .focused($isNameFieldFocused)
                .frame(width: displayNameFieldWidth, alignment: .leading)
                .padding(.horizontal, Self.displayNameHorizontalPadding)
                .padding(.vertical, 3)
                .background(AppTheme.Accent.fill)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous)
                        .stroke(AppTheme.Accent.border, lineWidth: 1)
                )
                .onSubmit(finishEditingDisplayName)
                .onChange(of: isNameFieldFocused) { _, isFocused in
                    if !isFocused {
                        finishEditingDisplayName()
                    }
                }
        } else {
            Text(verbatim: defaultedDisplayName)
                .font(displayNameFont)
                .foregroundStyle(AppTheme.Text.primary)
                .lineLimit(1)
                .fixedSize()
                .help("Click to edit dashboard name")
                .contentShape(Rectangle())
                .onTapGesture(perform: beginEditingDisplayName)
        }
    }

    private var displayNameFont: Font {
        .largeTitle.weight(.bold)
    }

    private var dismissingSpacer: some View {
        Spacer(minLength: 0)
            .contentShape(Rectangle())
            .onTapGesture(perform: dismissDisplayNameEditorIfNeeded)
    }

    private func nameEditorDismissArea<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .onTapGesture(perform: dismissDisplayNameEditorIfNeeded)
    }

    private func refreshAccessibilityStatus() {
        controlPermissionStatus = ControlPermission.status
    }

    private func openInsightsIfAvailable() {
        guard canViewInsights else {
            return
        }

        setInsightsPresented(true)
    }

    private func setInsightsPresented(_ isPresented: Bool) {
        scrollPosition.scrollTo(edge: .top)
        isInsightsViewPresented = isPresented
    }

    private func openModelPerformancePanel() {
        isModelPerformancePanelPresented = true
    }

    private func openModelUsagePanel() {
        isModelUsagePanelPresented = true
    }

    private func refreshStats(debounce: UInt64 = 0) {
        statsRefresher.request(container: modelContext.container, debounce: debounce) { summary in
            hasLoadedStatsSnapshot = true
            if statsSummary != summary {
                statsSummary = summary
            }
        }
    }

    // MARK: - Sections

    private func dashboardInsightsView(width: CGFloat) -> some View {
        DashboardInsightsView(
            selectedPeriod: $selectedInsightPeriod,
            summary: statsSummary,
            width: width,
            onBack: { setInsightsPresented(false) },
            onViewModelUsage: openModelUsagePanel,
            onViewModelPerformance: openModelPerformancePanel
        )
    }

    @ViewBuilder
    private var footerStarButtonLabel: some View {
        if starPrompt.openFailed {
            footerActionLabel(icon: "exclamationmark.triangle.fill", title: "Couldn't open — try again", color: AppTheme.Status.warningStrong)
        } else {
            switch starPrompt.completionState {
            case .starred:
                footerActionLabel(icon: "checkmark", title: "Starred — thank you!", color: AppTheme.Sidebar.license)
            case .opened:
                footerActionLabel(icon: "arrow.up.right", title: "GitHub opened", color: AppTheme.Sidebar.fallback)
            case .none:
                footerActionLabel(icon: "star", title: "Star on GitHub", color: AppTheme.Sidebar.fallback)
            }
        }
    }

    private var footerActionsView: some View {
        HStack(alignment: .center, spacing: 12) {
            if starPrompt.showsFooterStarButton {
                Button(action: { starPrompt.star() }) {
                    footerStarButtonLabel
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: true)
                .disabled(starPrompt.isStarring || starPrompt.completionState != .none)
                .animation(.easeInOut(duration: 0.15), value: starPrompt.openFailed)
            }

            Button(action: copySystemInfo) {
                footerActionLabel(
                    icon: isSystemInfoCopied ? "checkmark" : "doc.on.doc",
                    title: isSystemInfoCopied ? "Copied!" : "Copy System Info",
                    color: isSystemInfoCopied ? AppTheme.Sidebar.license : AppTheme.Sidebar.fallback
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: true)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSystemInfoCopied)
        }
    }

    @ViewBuilder
    private func footerActionLabel(icon: String, title: LocalizedStringKey, color: Color) -> some View {
        HStack(alignment: .center, spacing: 8) {
            DashboardIconGlyph(systemName: icon, color: color, size: 13, frameSize: 16)

            Text(title)
                .font(.body.weight(.medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .frame(height: DashboardLayout.footerButtonHeight)
        .background(AppGroupedCardBackground(cornerRadius: AppTheme.Radius.large))
    }

    private func copySystemInfo() {
        SystemInfoService.shared.copySystemInfoToClipboard()
        let spring = Animation.spring(response: 0.3, dampingFraction: 0.7)
        CopyFeedback.flash($isSystemInfoCopied, showing: spring, hiding: spring)
    }

    private var displayNameBinding: Binding<String> {
        Binding(
            get: {
                isEditingDisplayName ? displayNameDraft : defaultedDisplayName
            },
            set: { newValue in
                displayNameDraft = String(newValue.prefix(32))
            }
        )
    }

    private var displayNameFieldWidth: CGFloat {
        let name = isEditingDisplayName ? displayNameDraft : defaultedDisplayName
        let measuredWidth = (name as NSString).size(
            withAttributes: [
                .font: NSFont.systemFont(ofSize: Self.displayNameFontSize, weight: Self.displayNameFontWeight)
            ]
        ).width
        return min(
            max(measuredWidth + (Self.displayNameHorizontalPadding * 2) + 6, Self.displayNameMinWidth),
            Self.displayNameMaxWidth
        )
    }

    private var defaultedDisplayName: String {
        let storedName = sanitizedDisplayName(dashboardDisplayName)
        return storedName.isEmpty ? systemDisplayName : storedName
    }

    private var systemDisplayName: String {
        Self.systemAccountFirstName() ?? Self.fallbackDisplayName
    }

    private func beginEditingDisplayName() {
        displayNameDraft = defaultedDisplayName
        isEditingDisplayName = true
        DispatchQueue.main.async {
            isNameFieldFocused = true
        }
    }

    private func finishEditingDisplayName() {
        dashboardDisplayName = String(sanitizedDisplayName(displayNameDraft).prefix(32))
        isEditingDisplayName = false
        isNameFieldFocused = false

        if sanitizedDisplayName(dashboardDisplayName).isEmpty {
            dashboardDisplayName = ""
        }
    }

    private func dismissDisplayNameEditorIfNeeded() {
        if isEditingDisplayName {
            finishEditingDisplayName()
        }
    }

    private func sanitizedDisplayName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func systemAccountFirstName() -> String? {
        let fullName = sanitizedSystemName(NSFullUserName())

        if let fullName,
            let givenName = PersonNameComponentsFormatter().personNameComponents(from: fullName)?.givenName,
            !givenName.isEmpty
        {
            return givenName
        }

        if let fullName,
            let firstName = fullName.split(whereSeparator: \.isWhitespace).first
        {
            return String(firstName)
        }

        if let shortName = sanitizedSystemName(NSUserName()) {
            return
                shortName
                .split(separator: ".")
                .first
                .map(String.init) ?? shortName
        }

        return nil
    }

    private static func sanitizedSystemName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var greetingEmoji: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "☀️"
        case 17..<24: return "🌙"
        default: return "👋"
        }
    }

    private var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())

        switch hour {
        case 5..<12:
            return String(localized: "Good morning")
        case 12..<17:
            return String(localized: "Good afternoon")
        case 17..<24:
            return String(localized: "Good evening")
        default:
            return String(localized: "Hi")
        }
    }
}

private struct DashboardAccessibilityReminder: View {
    let status: ControlPermission.Status
    let onOpenSettings: () -> Void

    private var title: String {
        String(localized: "Allow VoiceInk in \(ControlPermission.settingsName)")
    }

    private var message: String {
        ControlPermission.statusNote
            ?? String(localized: "Required for VoiceInk to work properly.")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous)
                    .fill(AppTheme.Accent.fill)

                Image(systemName: "hand.raised")
                    .font(.title3.weight(.medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppTheme.Accent.primary)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    PermissionReasonButton(pane: .accessibility)
                }

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 12)

            Button("Open Settings", action: onOpenSettings)
                .glassSecondaryButton()
                .help("Open Settings")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppGroupedCardBackground())
    }
}

private struct DashboardNoModesReminder: View {
    let onOpenModes: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous)
                    .fill(AppTheme.Accent.fill)

                Image(systemName: ViewType.modes.icon)
                    .font(.title3.weight(.medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppTheme.Accent.primary)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text("Set Up a Mode")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("VoiceInk needs at least one mode to record. Create one to start dictating.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 12)

            Button("Manage Modes", action: onOpenModes)
                .glassSecondaryButton()
                .help("Open Modes settings")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppGroupedCardBackground())
    }
}

private struct DashboardWindowVisibilityReader: NSViewRepresentable {
    @Binding var isVisible: Bool

    func makeNSView(context: Context) -> VisibilityView {
        let view = VisibilityView()
        view.visibility = $isVisible
        return view
    }

    func updateNSView(_ view: VisibilityView, context: Context) {
        view.visibility = $isVisible
    }

    final class VisibilityView: NSView {
        var visibility: Binding<Bool>?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            let name = NSWindow.didChangeOcclusionStateNotification
            center.removeObserver(self, name: name, object: nil)
            if let window {
                center.addObserver(self, selector: #selector(occlusionDidChange(_:)), name: name, object: window)
            }

            // AppKit can attach this view during a SwiftUI update.
            DispatchQueue.main.async { [weak self] in
                self?.updateVisibility()
            }
        }

        @objc private func occlusionDidChange(_ notification: Notification) {
            updateVisibility()
        }

        private func updateVisibility() {
            guard let visibility else { return }
            let isVisible = window?.occlusionState.contains(.visible) ?? false
            if visibility.wrappedValue != isVisible {
                visibility.wrappedValue = isVisible
            }
        }
    }
}
