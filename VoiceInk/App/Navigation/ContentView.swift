import OSLog
import SwiftUI

enum ViewType: String, CaseIterable, Identifiable {
    case dashboard = "Dashboard"
    case modes = "Modes"
    case models = "AI Models"
    case transcribeAudio = "Transcribe Audio"
    case history = "History"
    case audio = "Audio"
    case dictionary = "Dictionary"
    case settings = "Settings"
    case license = "VoiceInk Pro"

    var id: String { rawValue }
}

final class MainWindowNavigation: ObservableObject {
    static let shared = MainWindowNavigation()

    @Published var selectedView: ViewType = .dashboard
    @Published var dictionarySettingsRequested = false
    /// Asks AI Models to open its Model Settings panel on this tab.
    @Published var modelSettingsRequest: ModelSettingsSection?
    /// Asks AI Models to show only this part of the catalog.
    @Published var modelCatalogScopeRequest: ModelCatalogScope?
    @Published var historySettingsRequested = false
    /// Asks Modes to open this mode's editor.
    @Published var modeEditRequest: UUID?
    /// Asks AI Models to open this model's or provider's panel.
    @Published var modelFocusRequest: ModelCatalogFocus?
    /// Asks Dictionary to show this tab.
    @Published var dictionarySectionRequest: DictionarySettingsView.DictionarySection?
    /// The setting search wants scrolled to and outlined.
    @Published var searchHighlight: SearchHighlightRequest?

    private init() {}

    func navigate(to destination: String) {
        guard let viewType = ViewType(rawValue: destination) else {
            return
        }

        navigate(to: viewType)
    }

    func navigate(to destination: ViewType) {
        selectedView = destination
    }

    func openDictionarySettings() {
        dictionarySettingsRequested = true
        navigate(to: .dictionary)
    }

    /// Takes the user to where a search result lives, opening its panel and tab, and
    /// outlines the setting itself when there is one.
    func open(_ destination: AppSearchDestination, highlighting anchor: SearchAnchor?) {
        searchHighlight = anchor.map { SearchHighlightRequest(anchor: $0) }

        switch destination {
        case .page(let viewType):
            navigate(to: viewType)
        case .dictionarySettings:
            openDictionarySettings()
        case .modelSettings(let section):
            modelSettingsRequest = section
            navigate(to: .models)
        case .modelCatalog(let scope):
            modelCatalogScopeRequest = scope
            navigate(to: .models)
        case .historySettings:
            historySettingsRequested = true
            navigate(to: .history)
        case .mode(let id):
            modeEditRequest = id
            navigate(to: .modes)
        case .model(let focus):
            modelFocusRequest = focus
            navigate(to: .models)
        case .dictionaryTab(let section):
            dictionarySectionRequest = section
            navigate(to: .dictionary)
        }
    }
}

/// One item in the AI Models catalog that search can open.
enum ModelCatalogFocus: Hashable {
    case localModel(name: String)
    case provider(key: String)
    case customTranscription(UUID)
}

/// The tabs of AI Models › Model Settings.
enum ModelSettingsSection: Hashable {
    case transcription
    case enhancement
}

struct ContentView: View {
    private let logger = Logger(subsystem: "com.prakashjoshipax.voiceink", category: "ContentView")
    private static let detailBackgroundTintOpacity = 0.50
    @EnvironmentObject private var navigation: MainWindowNavigation
    @EnvironmentObject private var transcriptionModelManager: TranscriptionModelManager
    @State private var searchText = ""
    @State private var searchFocusRequest = 0
    @State private var searchSelection = 0
    /// Worked out once per query rather than on every redraw.
    @State private var searchResults: [AppSearchResult] = []

    private var searchQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !searchQuery.isEmpty
    }

    var body: some View {
        HStack(spacing: 0) {
            AppSidebar(
                selectedView: $navigation.selectedView,
                searchText: $searchText,
                searchFocusRequest: searchFocusRequest,
                isSearching: isSearching,
                onSearchSubmit: openSelectedSearchResult,
                onSearchMove: moveSearchSelection
            )

            detailContent
        }
        // Behind everything, so it also shows under the sidebar's rounded trailing corners.
        .background(windowBackground)
        .background(findShortcut)
        .frame(
            minWidth: AppWindowLayout.minimumWidth,
            maxWidth: .infinity,
            minHeight: AppWindowLayout.minimumHeight,
            maxHeight: .infinity
        )
        .onAppear {
            logger.notice("ContentView appeared")
        }
        .onDisappear {
            logger.notice("ContentView disappeared")
        }
        .onReceive(NotificationCenter.default.publisher(for: .navigateToDestination)) { notification in
            if let destination = notification.userInfo?["destination"] as? String {
                logger.notice("navigateToDestination received: \(destination, privacy: .public)")
                searchText = ""
                navigation.navigate(to: destination)
            }
        }
        .onChange(of: navigation.selectedView) { _, _ in
            // Navigating from anywhere else (a reminder, the menu bar) leaves search.
            searchText = ""
        }
        .onChange(of: searchQuery) { _, query in
            searchSelection = 0
            searchResults = query.isEmpty ? [] : AppSearchIndex.results(for: query, library: searchLibrary)
        }
    }

    /// The user's modes, models and providers, as they are now.
    private var searchLibrary: AppSearchLibrary {
        AppSearchLibrary(
            modes: ModeManager.shared.configurations,
            models: transcriptionModelManager.allAvailableModels,
            providers: ProviderDescriptor.catalog
        )
    }

    @ViewBuilder
    private var detailContent: some View {
        Group {
            if isSearching {
                AppSearchResultsView(
                    query: searchQuery,
                    results: searchResults,
                    selectedIndex: searchSelection,
                    onOpen: open
                )
            } else {
                detailView(for: navigation.selectedView)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var windowBackground: some View {
        ZStack {
            VisualEffectView(
                material: .sidebar,
                blendingMode: .behindWindow
            )

            AppTheme.Surface.window
                .opacity(Self.detailBackgroundTintOpacity)
        }
        .ignoresSafeArea()
    }

    /// ⌘F puts the cursor in the sidebar search field from anywhere in the window.
    private var findShortcut: some View {
        Button("Search") {
            searchFocusRequest += 1
        }
        .keyboardShortcut("f", modifiers: .command)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func moveSearchSelection(by offset: Int) {
        let count = searchResults.count
        guard count > 0 else { return }
        searchSelection = min(max(searchSelection + offset, 0), count - 1)
    }

    private func openSelectedSearchResult() {
        let results = searchResults
        guard results.indices.contains(searchSelection) else { return }
        open(results[searchSelection])
    }

    private func open(_ result: AppSearchResult) {
        searchText = ""
        navigation.open(result.destination, highlighting: result.anchor)
    }

    @ViewBuilder
    private func detailView(for viewType: ViewType) -> some View {
        switch viewType {
        case .dashboard:
            DashboardView()
        case .models:
            ModelManagementView()
        case .transcribeAudio:
            AudioTranscribeView()
        case .history:
            HistoryView()
        case .audio:
            AudioSetupView()
        case .dictionary:
            DictionarySettingsView()
        case .modes:
            ModeView()
        case .settings:
            SettingsView()
        case .license:
            LicenseManagementView()
        }
    }
}
