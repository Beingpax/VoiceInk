import SwiftData
import SwiftUI

struct HistoryView: View {
    private struct PaginationCursor {
        let timestamp: Date
        let id: UUID
    }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var navigation: MainWindowNavigation
    @State private var searchText = ""
    @State private var detailTranscription: Transcription?
    @FocusState private var isSearchFocused: Bool
    @State private var selectedTranscriptions: Set<Transcription> = []
    @State private var showDeleteConfirmation = false
    /// A single recording waiting for delete confirmation (from its right-click menu).
    @State private var pendingDeletion: Transcription?
    @State private var activePanel: HistoryPanel?
    @State private var displayedTranscriptions: [Transcription] = []
    @State private var isLoading = false
    @State private var hasMoreContent = true
    @State private var paginationCursor: PaginationCursor?
    @State private var isViewCurrentlyVisible = false
    /// The mode name to show, or nil for every mode.
    @State private var modeFilter: String?
    // Seeded from the last visit so the filter row shows at once.
    @State private var modeOptions: [HistoryModeOption] = HistoryModeOptionsCache.options ?? []
    @State private var hasLoadedModes = HistoryModeOptionsCache.options != nil

    private let exportService = VoiceInkCSVExportService()
    private let pageSize = 40

    @Query(Self.createLatestTranscriptionIndicatorDescriptor()) private var latestTranscriptionIndicator:
        [Transcription]

    private static func createLatestTranscriptionIndicatorDescriptor() -> FetchDescriptor<Transcription> {
        var descriptor = FetchDescriptor<Transcription>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return descriptor
    }

    private func cursorQueryDescriptor(after cursor: PaginationCursor? = nil) -> FetchDescriptor<Transcription> {
        var descriptor = FetchDescriptor<Transcription>(
            sortBy: [
                SortDescriptor(\Transcription.timestamp, order: .reverse),
                SortDescriptor(\Transcription.id, order: .reverse),
            ]
        )

        if !searchText.isEmpty {
            let query = searchText
            if let cursor {
                let cursorTimestamp = cursor.timestamp
                let cursorID = cursor.id
                descriptor.predicate = #Predicate<Transcription> { transcription in
                    (transcription.text.localizedStandardContains(query)
                        || (transcription.enhancedText?.localizedStandardContains(query) ?? false))
                        && (transcription.timestamp < cursorTimestamp
                            || (transcription.timestamp == cursorTimestamp && transcription.id < cursorID))
                }
            } else {
                descriptor.predicate = #Predicate<Transcription> { transcription in
                    transcription.text.localizedStandardContains(query)
                        || (transcription.enhancedText?.localizedStandardContains(query) ?? false)
                }
            }
        } else if let cursor {
            let cursorTimestamp = cursor.timestamp
            let cursorID = cursor.id
            descriptor.predicate = #Predicate<Transcription> { transcription in
                transcription.timestamp < cursorTimestamp
                    || (transcription.timestamp == cursorTimestamp && transcription.id < cursorID)
            }
        }

        descriptor.predicate = limitedToModeFilter(descriptor.predicate)

        // Fetch one extra row so the UI can determine whether another page exists.
        descriptor.fetchLimit = pageSize + 1

        return descriptor
    }

    /// Narrows a predicate to the selected mode, if one is selected.
    private func limitedToModeFilter(_ base: Predicate<Transcription>?) -> Predicate<Transcription>? {
        guard let modeFilter else { return base }
        let mode: String? = modeFilter
        guard let base else {
            return #Predicate<Transcription> { transcription in
                transcription.modeName == mode
            }
        }
        return #Predicate<Transcription> { transcription in
            base.evaluate(transcription) && transcription.modeName == mode
        }
    }

    /// Every mode in history, most used first. Reads every row, so it uses a background context.
    private func loadModeOptions() {
        let container = modelContext.container
        Task {
            let options = await Task.detached(priority: .utility) { () -> [HistoryModeOption]? in
                let context = ModelContext(container)
                var descriptor = FetchDescriptor<Transcription>()
                descriptor.propertiesToFetch = [\.modeName, \.modeEmoji]
                guard let transcriptions = try? context.fetch(descriptor) else { return nil }

                var counts: [String: Int] = [:]
                var icons: [String: String] = [:]
                for transcription in transcriptions {
                    // Keep the stored name as is: the filter matches it exactly.
                    guard let name = transcription.modeName,
                        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    else { continue }
                    counts[name, default: 0] += 1
                    if icons[name] == nil, let emoji = transcription.modeEmoji {
                        icons[name] = emoji
                    }
                }
                return counts
                    .map { HistoryModeOption(name: $0.key, iconValue: icons[$0.key], count: $0.value) }
                    .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
            }.value

            if let options {
                modeOptions = options
                HistoryModeOptionsCache.options = options
            }
            hasLoadedModes = true
        }
    }

    /// After a new dictation, adds its mode to the filter row if it's new, without rereading history.
    private func includeMode(of transcription: Transcription?) {
        guard let transcription,
            let name = transcription.modeName,
            !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !modeOptions.contains(where: { $0.name == name })
        else { return }
        modeOptions.append(HistoryModeOption(name: name, iconValue: transcription.modeEmoji, count: 1))
        HistoryModeOptionsCache.options = modeOptions
    }

    private var allSelected: Bool {
        !displayedTranscriptions.isEmpty && displayedTranscriptions.allSatisfy { selectedTranscriptions.contains($0) }
    }

    private func openDetail(_ transcription: Transcription) {
        activePanel = nil
        isSearchFocused = false
        detailTranscription = transcription
    }

    private func closeDetail() {
        activePanel = nil
        detailTranscription = nil
        isSearchFocused = true
    }

    var body: some View {
        ZStack {
            // Kept mounted so closing a recording preserves the scroll position.
            historyContent
                .blur(radius: detailTranscription == nil ? 0 : 3)
                .allowsHitTesting(detailTranscription == nil)
                .disabled(detailTranscription != nil)
                .accessibilityHidden(detailTranscription != nil)
                .zIndex(0)

            // Fixed stacking order, so nothing flashes in front of the sheet on close.
            if detailTranscription != nil {
                AppTheme.Surface.scrim
                    .ignoresSafeArea()
                    // Reaches under the sidebar so its rounded corners are dimmed too.
                    .padding(.leading, -SidebarLayout.trailingRadius)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: closeDetail)
                    .accessibilityHidden(true)
                    .transition(.opacity)
                    .zIndex(1)
            }

            if let transcription = detailTranscription {
                detailView(for: transcription)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    .zIndex(2)
            }
        }
        // Fade only on open and close; flipping between recordings swaps instantly.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: detailTranscription != nil)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.container, edges: .top)
        .sidePanel(
            isPresented: .init(
                get: { activePanel != nil },
                set: { if !$0 { activePanel = nil } }
            ),
            dismissOnExitCommand: false
        ) {
            panelContent
        }
        .onExitCommand {
            if activePanel != nil {
                activePanel = nil
            } else if detailTranscription != nil {
                closeDetail()
            } else if !selectedTranscriptions.isEmpty {
                selectedTranscriptions.removeAll()
            }
        }
        .alert("Delete Selected Items?", isPresented: $showDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                deleteSelectedTranscriptions()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                String(
                    localized:
                        "This action cannot be undone. Are you sure you want to delete \(selectedTranscriptions.count) items?"
                ))
        }
        .onAppear {
            isViewCurrentlyVisible = true
            loadModeOptions()
            Task { await loadInitialContent() }
        }
        .onDisappear {
            isViewCurrentlyVisible = false
        }
        .onChange(of: navigation.historySettingsRequested, initial: true) { _, requested in
            guard requested else { return }
            navigation.historySettingsRequested = false
            detailTranscription = nil
            activePanel = .settings
        }
        .onChange(of: searchText) { _, _ in
            Task {
                resetPagination()
                await loadInitialContent()
            }
        }
        .onChange(of: modeFilter) { _, _ in
            Task {
                resetPagination()
                await loadInitialContent()
            }
        }
        .onChange(of: latestTranscriptionIndicator.first?.id) { oldId, newId in
            guard isViewCurrentlyVisible else { return }
            if newId != oldId {
                includeMode(of: latestTranscriptionIndicator.first)
                Task {
                    resetPagination()
                    await loadInitialContent()
                }
            }
        }
    }

    private var historyContent: some View {
        QuickPanelScaffold(leadingBleed: SidebarLayout.trailingRadius) {
            layoutContent
        } header: {
            searchHeader
        } footer: {
            selectionBar
        }
    }

    private var layoutContent: some View {
        HistoryInboxList(
            transcriptions: displayedTranscriptions,
            selectedTranscriptions: selectedTranscriptions,
            hasMoreContent: hasMoreContent,
            isLoading: isLoading,
            modeOptions: modeOptions,
            isLoadingModes: !hasLoadedModes,
            selectedMode: $modeFilter,
            hasSearchQuery: !searchText.isEmpty,
            onOpen: openDetail,
            onToggleCheck: toggleSelection,
            onDelete: { pendingDeletion = $0 },
            onLoadMore: { Task { await loadMoreContent() } }
        )
        .alert(
            "Delete This Transcription?",
            isPresented: Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } })
        ) {
            Button("Delete", role: .destructive) {
                if let transcription = pendingDeletion {
                    deleteTranscription(transcription)
                }
                pendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                pendingDeletion = nil
            }
        } message: {
            Text("This action cannot be undone.")
        }
    }

    // MARK: - Detail

    private func detailView(for transcription: Transcription) -> some View {
        HistoryJournalDetailView(
            transcription: transcription,
            onClose: closeDetail,
            onNewer: adjacentAction(from: transcription, offset: -1),
            onOlder: adjacentAction(from: transcription, offset: 1),
            onTranscriptionUpdated: { updated in
                guard detailTranscription?.id == transcription.id else { return }
                detailTranscription = updated
            }
        )
    }

    /// Moves the open detail to the newer (-1) or older (+1) neighbour, or nil when there is none.
    private func adjacentAction(from transcription: Transcription, offset: Int) -> (() -> Void)? {
        guard let index = displayedTranscriptions.firstIndex(where: { $0.id == transcription.id }) else {
            return nil
        }
        let targetIndex = index + offset
        guard displayedTranscriptions.indices.contains(targetIndex) else { return nil }
        let target = displayedTranscriptions[targetIndex]

        return {
            detailTranscription = target
            // Fetch the next page early so flipping older never stops at the page edge.
            if offset > 0, targetIndex >= displayedTranscriptions.count - 2, hasMoreContent {
                Task { await loadMoreContent() }
            }
        }
    }

    // MARK: - Search Header

    private var searchHeader: some View {
        HistorySearchHeader(
            searchText: $searchText,
            searchFocus: $isSearchFocused,
            isSearching: isLoading
        ) {
            Spacer()
            HistoryIconButton(systemName: "gearshape", help: "History settings") {
                activePanel = .settings
            }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 8) {
            if !selectedTranscriptions.isEmpty {
                Text(String(format: String(localized: "%lld selected"), Int64(selectedTranscriptions.count)))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AppTheme.Text.secondary)

                Spacer(minLength: 8)

                HistoryCommandButton("Analyze", systemImage: "chart.bar.xaxis") {
                    activePanel = .analysis
                }

                HistoryCommandButton("Export", systemImage: "square.and.arrow.up") {
                    exportService.exportTranscriptionsToCSV(transcriptions: Array(selectedTranscriptions))
                }

                HistoryCommandButton("Delete", systemImage: "trash", isDestructive: true) {
                    showDeleteConfirmation = true
                }
            }

            if !allSelected {
                HistoryCommandButton("Select All") {
                    Task { await selectAllTranscriptions() }
                }
                .disabled(displayedTranscriptions.isEmpty)
            }

            if !selectedTranscriptions.isEmpty {
                HistoryCommandButton("Deselect All") {
                    selectedTranscriptions.removeAll()
                }
            }

            if selectedTranscriptions.isEmpty {
                Spacer()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: HistoryLayout.actionBarHeight)
    }

    // MARK: - Side Panel

    @ViewBuilder
    private var panelContent: some View {
        if let activePanel {
            switch activePanel {
            case .analysis:
                HistoryAnalysisPanelView(
                    transcriptions: Array(selectedTranscriptions),
                    onClose: { self.activePanel = nil }
                )
                .id(selectedTranscriptions.count)
            case .settings:
                HistorySettingsPanel(onClose: { self.activePanel = nil })
            }
        }
    }

    // MARK: - Data Loading

    @MainActor
    private func loadInitialContent() async {
        isLoading = true
        defer { isLoading = false }

        do {
            paginationCursor = nil
            let items = try modelContext.fetch(cursorQueryDescriptor())
            let page = Array(items.prefix(pageSize))
            displayedTranscriptions = page
            paginationCursor = page.last.map { PaginationCursor(timestamp: $0.timestamp, id: $0.id) }
            hasMoreContent = items.count > pageSize
        } catch {
            print("Error loading transcriptions: \(error)")
        }
    }

    @MainActor
    private func loadMoreContent() async {
        guard !isLoading, hasMoreContent, let paginationCursor else { return }

        isLoading = true
        defer { isLoading = false }

        do {
            let items = try modelContext.fetch(cursorQueryDescriptor(after: paginationCursor))
            let page = Array(items.prefix(pageSize))
            displayedTranscriptions.append(contentsOf: page)
            self.paginationCursor = page.last.map { PaginationCursor(timestamp: $0.timestamp, id: $0.id) }
            hasMoreContent = items.count > pageSize
        } catch {
            print("Error loading more transcriptions: \(error)")
        }
    }

    @MainActor
    private func resetPagination() {
        displayedTranscriptions = []
        paginationCursor = nil
        hasMoreContent = true
        isLoading = false
    }

    // MARK: - Selection & Deletion

    private func toggleSelection(_ transcription: Transcription) {
        if selectedTranscriptions.contains(transcription) {
            selectedTranscriptions.remove(transcription)
        } else {
            selectedTranscriptions.insert(transcription)
        }
    }

    private func performDeletion(for transcription: Transcription) {
        if let url = transcription.availableHistoryAudioURL {
            do {
                try FileManager.default.removeItem(at: url)
            } catch {
                print("Error deleting audio file: \(error.localizedDescription)")
            }
        }

        if detailTranscription?.id == transcription.id {
            closeDetail()
        }

        selectedTranscriptions.remove(transcription)
        modelContext.delete(transcription)
    }

    private func deleteSelectedTranscriptions() {
        for transcription in selectedTranscriptions {
            performDeletion(for: transcription)
        }
        selectedTranscriptions.removeAll()

        Task {
            do {
                try modelContext.save()
                NotificationCenter.default.post(name: .transcriptionDeleted, object: nil)
                loadModeOptions()
                await loadInitialContent()
            } catch {
                print("Error saving deletion: \(error.localizedDescription)")
                await loadInitialContent()
            }
        }
    }

    /// Deletes one recording (from its right-click menu), leaving any other selection as it is.
    private func deleteTranscription(_ transcription: Transcription) {
        performDeletion(for: transcription)

        Task {
            do {
                try modelContext.save()
                NotificationCenter.default.post(name: .transcriptionDeleted, object: nil)
                loadModeOptions()
                await loadInitialContent()
            } catch {
                print("Error saving deletion: \(error.localizedDescription)")
                await loadInitialContent()
            }
        }
    }

    @MainActor
    private func selectAllTranscriptions() async {
        do {
            var allDescriptor = FetchDescriptor<Transcription>()

            if !searchText.isEmpty {
                let query = searchText
                allDescriptor.predicate = #Predicate<Transcription> { transcription in
                    transcription.text.localizedStandardContains(query)
                        || (transcription.enhancedText?.localizedStandardContains(query) ?? false)
                }
            }

            allDescriptor.predicate = limitedToModeFilter(allDescriptor.predicate)
            allDescriptor.propertiesToFetch = [\.id]
            let allTranscriptions = try modelContext.fetch(allDescriptor)
            selectedTranscriptions = Set(displayedTranscriptions)
            selectedTranscriptions.formUnion(allTranscriptions)
        } catch {
            print("Error selecting all transcriptions: \(error)")
        }
    }
}

/// The History mode list from the last load, kept for the app's lifetime. Main thread only.
private enum HistoryModeOptionsCache {
    static var options: [HistoryModeOption]?
}

private enum HistoryPanel {
    case analysis
    case settings
}

/// A mode that appears in history, for the filter row.
struct HistoryModeOption: Identifiable, Equatable {
    let name: String
    let iconValue: String?
    let count: Int

    var id: String { name }

    var icon: ModeIcon? {
        guard let value = iconValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value.isValidEmoji ? .emoji(value) : .symbol(value)
    }
}
