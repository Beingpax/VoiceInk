import AppKit
import Foundation
import SwiftData
import SwiftUI

struct DashboardContent: View {
    private static let insightsUnlockDuration: TimeInterval = 30 * 60
    private static let peakHoursUnlockDuration: TimeInterval = 30 * 60
    // Bigger histories wait longer to batch back-to-back sessions.
    private static let largeStatsHistoryMetricCount = 2_000
    private static let statsRefreshDebounceNanoseconds: UInt64 = 750_000_000
    private static let largeStatsRefreshDebounceNanoseconds: UInt64 = 2_500_000_000
    let modelContext: ModelContext

    @State private var statsSummary: DashboardStatsSummary = .empty
    @State private var hasLoadedStatsSnapshot: Bool = false
    /// Loads stats in the background. Not observed, so its bookkeeping never redraws this view.
    @State private var statsRefresher = DashboardStatsRefresher()
    @State private var isWindowVisible = false
    @State private var isModelPerformancePanelPresented = false
    @State private var isModelUsagePanelPresented = false
    @State private var isInsightsViewPresented = false
    @State private var selectedInsightPeriod: DashboardInsightPeriod = .allTime
    @ObservedObject private var permissions = PermissionMonitor.shared
    @EnvironmentObject private var navigation: MainWindowNavigation
    @EnvironmentObject private var engine: VoiceInkEngine
    @EnvironmentObject private var recordingShortcutManager: RecordingShortcutManager
    @EnvironmentObject private var recorderUIManager: RecorderUIManager
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager
    @ObservedObject private var modeManager = ModeManager.shared
    @ObservedObject private var starPrompt = GitHubStarPromptCoordinator.shared
    @State private var isSystemInfoCopied = false
    @AppStorage(AutoLearnSettings.isEnabledKey) private var isAutoLearnEnabled = true
    @AppStorage(AutoLearnSettings.hasFailureKey) private var hasAutoLearnFailure = false
    @Query(Self.recentTranscriptionsDescriptor()) private var recentTranscriptionCandidates: [Transcription]
    @Query(Self.firstRecordDescriptor(SessionMetric.self)) private var firstSessionMetric: [SessionMetric]
    @Query(Self.firstRecordDescriptor(VocabularyWord.self)) private var firstVocabularyWord: [VocabularyWord]
    @Query(Self.firstRecordDescriptor(WordReplacement.self)) private var firstWordReplacement: [WordReplacement]

    private static func firstRecordDescriptor<Model: PersistentModel>(_: Model.Type) -> FetchDescriptor<Model> {
        var descriptor = FetchDescriptor<Model>()
        descriptor.fetchLimit = 1
        return descriptor
    }

    private static func recentTranscriptionsDescriptor() -> FetchDescriptor<Transcription> {
        var descriptor = FetchDescriptor<Transcription>(
            sortBy: [SortDescriptor(\Transcription.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 25
        return descriptor
    }

    init(
        modelContext: ModelContext
    ) {
        self.modelContext = modelContext

        let cachedSummary = DashboardStatsCache.shared.currentSummary()
        _statsSummary = State(initialValue: cachedSummary ?? .empty)
        _hasLoadedStatsSnapshot = State(initialValue: cachedSummary != nil)
    }

    var body: some View {
        GeometryReader { geometry in
            let contentWidth = DashboardLayout.contentWidth(for: geometry.size.width)

            ZStack(alignment: .top) {
                if isInsightsViewPresented && canViewInsights {
                    AppTheme.Insights.page
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }

                ScrollView {
                    Group {
                        if isInsightsViewPresented && canViewInsights {
                            dashboardInsightsView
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
                }
            }
        }
        .task {
            refreshStats()
        }
        .onAppear {
            permissions.refresh()
        }
        .background(DashboardWindowVisibilityReader(isVisible: $isWindowVisible))
        .onReceive(LifecycleObserver.shared.publisher(for: .applicationDidBecomeActive)) { _ in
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
            ModelPerformancePanel(
                summaries: selectedModelPerformance
            ) {
                isModelPerformancePanelPresented = false
            }
        }
        .sidePanel(isPresented: $isModelUsagePanelPresented) {
            ModelUsagePanel(
                summary: selectedModelUsage
            ) {
                isModelUsagePanelPresented = false
            }
        }
    }

    private func dashboardMainContent(availableWidth: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            summarySection

            DashboardCaptureReadinessCard(
                engine: engine, shortcuts: recordingShortcutManager, hasCompletedDictation: !firstSessionMetric.isEmpty
            ) {
                Task { await recorderUIManager.toggleRecordingFromSetup() }
            }

            if hasAutoLearnFailure, isAutoLearnEnabled {
                Button {
                    MainWindowNavigation.shared.openDictionarySettings()
                } label: {
                    Label("Auto-Learn needs attention. Open Dictionary Settings.", appSymbol: "exclamationmark.triangle")
                }
                .buttonStyle(.link)
            }

            if !isAccessibilityEnabled {
                accessibilityReminder.livePermissionRefresh()
            }

            if !setupSteps.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Get started").font(.headline).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                    DashboardGettingStarted(steps: setupSteps) { destination in
                        navigation.navigate(to: destination)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Recent activity").font(.headline).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("View history") { navigation.navigate(to: .history) }.buttonStyle(.borderless)
                }
                if recentDashboardTranscriptions.isEmpty {
                    HStack(spacing: 14) {
                        Image(appSymbol: "waveform").font(.title2).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Your words will appear here").font(.headline)
                            Text("Dictate in any app, then come back to your recent transcriptions.").font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(20).background(AppCardBackground())
                } else {
                    DashboardTranscriptCards(transcriptions: recentDashboardTranscriptions)
                }
            }

            Spacer(minLength: DashboardLayout.footerTopSpacing)
            footerActionsView.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(width: availableWidth, alignment: .topLeading)
    }

    private var summarySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Menu {
                    Picker("Period", selection: $selectedInsightPeriod) {
                        ForEach(DashboardInsightPeriod.allCases) { period in Text(period.title).tag(period) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    HStack(spacing: 6) {
                        Text(selectedInsightPeriod.title)
                        Image(appSymbol: "chevron.up.chevron.down").font(.system(size: 10, weight: .medium))
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .appHoverHighlight()
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .foregroundStyle(.secondary).accessibilityLabel("Statistics period")
                Spacer()
                Button("View insights", action: openInsightsIfAvailable).buttonStyle(.borderless)
                    .disabled(
                        !canViewInsights
                    )
                    .help(insightsActionHelp)
            }
            HStack(spacing: 0) {
                summaryMetric(Formatters.formattedNumber(selectedTotals.words), title: "Words")
                Divider().frame(height: 32)
                summaryMetric(Formatters.formattedNumber(selectedTotals.count), title: "Dictations")
                Divider().frame(height: 32)
                summaryMetric(
                    selectedTotals.duration > 0
                        ? String(Int(Double(selectedTotals.words) * 60 / selectedTotals.duration)) : "—",
                    title: "Words / min")
                Divider().frame(height: 32)
                summaryMetric(Formatters.formattedSavedTime(selectedTimeSavedSummary.timeSaved), title: "Time saved")
            }
            .padding(.vertical, 22)
            .appGlassCard()
        }
    }

    private var setupSteps: [DashboardSetupGuide.Step] {
        DashboardSetupGuide.steps(
            for: .init(
                modes: modeManager.configurations,
                installedLocalModelNames: transcriptionModelManager.installedLocalModelNames,
                hasRecordingShortcut: recordingShortcutManager.hotkeyAvailability != .unconfigured,
                hasDictionaryEntries: !firstVocabularyWord.isEmpty || !firstWordReplacement.isEmpty
            ))
    }

    private func summaryMetric(_ value: String, title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(value).font(.system(size: 23, weight: .semibold)).monospacedDigit()
            Text(title).font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 22).accessibilityElement(children: .combine)
    }

    private var recentDashboardTranscriptions: [Transcription] {
        // In menu bar mode the window stays alive while hidden and this query re-runs after every save,
        // so it's only read while the window is visible.
        guard isWindowVisible else { return [] }
        return Array(
            recentTranscriptionCandidates
                .filter { transcription in
                    isRecentDashboardTranscription(transcription)
                }
                .prefix(5)
        )
    }

    private func isRecentDashboardTranscription(_ transcription: Transcription) -> Bool {
        let text = transcription.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return false
        }

        if transcription.transcriptionStatus == TranscriptionStatus.failed.rawValue
            || transcription.transcriptionStatus == TranscriptionStatus.canceled.rawValue
        {
            return false
        }

        return text.range(of: "Transcription Failed:", options: [.caseInsensitive, .anchored]) == nil
    }

    private var selectedDailyActivityPoints: [DashboardProductivityPoint] {
        let windows = DashboardPeriodWindows()
        let start: Date
        switch selectedInsightPeriod {
        case .today: start = windows.todayInterval.start
        case .lastSevenDays: start = windows.recentSevenDayInterval.start
        case .lastThirtyDays: start = windows.recentThirtyDayInterval.start
        case .thisYear: start = windows.thisYearInterval.start
        case .allTime: return statsSummary.allTimeDailyActivity
        }
        return statsSummary.allTimeDailyActivity.filter { $0.date >= start }
    }

    private var selectedModelPerformance: [ModelPerformanceSummary] {
        statsSummary.modelPerformance(for: selectedInsightPeriod)
    }

    private var selectedModelUsage: ModelUsageSummary {
        statsSummary.modelUsage(for: selectedInsightPeriod)
    }

    private var selectedPeakHours: DashboardPeakHoursSummary {
        statsSummary.peakHours(for: selectedInsightPeriod)
    }

    private var selectedTotals: DashboardMetricTotals {
        statsSummary.totals(for: selectedInsightPeriod)
    }

    private var selectedTimeSavedSummary: DashboardTimeSavedSummary {
        return DashboardTimeSavedSummary(
            timeSaved: DashboardTimeSaving.timeSaved(words: selectedTotals.words, duration: selectedTotals.duration),
            wordCount: selectedTotals.words,
            sessionCount: selectedTotals.count
        )
    }

    private var canViewInsights: Bool {
        hasLoadedStatsSnapshot && statsSummary.totalDuration >= Self.insightsUnlockDuration
    }

    private var canViewPeakHours: Bool {
        hasLoadedStatsSnapshot && selectedTotals.duration >= Self.peakHoursUnlockDuration && selectedPeakHours.hasData
    }

    private var shouldLockPeakHours: Bool {
        hasLoadedStatsSnapshot && !canViewPeakHours
    }

    private var statsRefreshDebounce: UInt64 {
        statsSummary.totalCount < Self.largeStatsHistoryMetricCount
            ? Self.statsRefreshDebounceNanoseconds
            : Self.largeStatsRefreshDebounceNanoseconds
    }

    private var insightsActionHelp: String {
        if canViewInsights {
            return String(localized: "View dashboard insights")
        }

        return String(localized: "Continue using VoiceInk to unlock these stats.")
    }

    private var accessibilityReminder: some View {
        DashboardAccessibilityReminder(onOpenSettings: openAccessibilitySettings)
    }

    private var isAccessibilityEnabled: Bool { permissions.snapshot.accessibility }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func openInsightsIfAvailable() {
        guard canViewInsights else {
            return
        }

        isInsightsViewPresented = true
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

    private var dashboardInsightsView: some View {
        DashboardInsightsView(
            selectedPeriod: $selectedInsightPeriod,
            dailyActivityPoints: selectedDailyActivityPoints,
            allTimeDailyActivityPoints: statsSummary.allTimeDailyActivity,
            peakHoursSummary: selectedPeakHours,
            isPeakHoursLocked: shouldLockPeakHours,
            timeSavedSummary: selectedTimeSavedSummary,
            modelUsage: selectedModelUsage,
            modelPerformanceSummaries: selectedModelPerformance,
            onBack: { isInsightsViewPresented = false },
            onViewModelUsage: openModelUsagePanel,
            onViewModelPerformance: openModelPerformancePanel
        )
    }

    @ViewBuilder
    private var footerStarButtonLabel: some View {
        if starPrompt.openFailed {
            footerActionLabel(icon: "exclamationmark.triangle.fill", title: "Couldn't open — try again", color: .orange)
        } else {
            switch starPrompt.completionState {
            case .starred:
                footerActionLabel(icon: "checkmark", title: "Starred — thank you!", color: AppTheme.Status.positive)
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
                    color: isSystemInfoCopied ? AppTheme.Status.positive : AppTheme.Sidebar.fallback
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
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .frame(height: DashboardLayout.footerButtonHeight)
        .background(AppCardBackground(cornerRadius: 18))
    }

    private func copySystemInfo() {
        SystemInfoService.shared.copySystemInfoToClipboard()
        let spring = Animation.spring(response: 0.3, dampingFraction: 0.7)
        CopyFeedback.flash($isSystemInfoCopied, showing: spring, hiding: spring)
    }
}

private struct DashboardAccessibilityReminder: View {
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(AppTheme.Accent.fill)

                Image(appSymbol: "hand.raised")
                    .font(.system(size: 15, weight: .medium))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppTheme.Accent.primary)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 3) {
                Text("Enable Accessibility Access")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text("Allows pasting into other apps and shortcuts that need global input monitoring.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 12)

            Button("Open Settings", action: onOpenSettings)
                .controlSize(.small)
                .help("Open Accessibility settings")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppCardBackground(cornerRadius: 16))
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
