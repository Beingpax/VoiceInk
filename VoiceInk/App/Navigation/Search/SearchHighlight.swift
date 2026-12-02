import SwiftUI

/// A setting search can land on. The view marked with `.searchAnchor(_:)` scrolls into view
/// and flashes when its result is opened.
struct SearchAnchor: Hashable {
    let rawValue: String

    private init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    // Settings
    static let primaryShortcut = SearchAnchor("primaryShortcut")
    static let secondaryShortcut = SearchAnchor("secondaryShortcut")
    static let pasteLastOriginal = SearchAnchor("pasteLastOriginal")
    static let pasteLastEnhanced = SearchAnchor("pasteLastEnhanced")
    static let retryLastTranscription = SearchAnchor("retryLastTranscription")
    static let cancelRecording = SearchAnchor("cancelRecording")
    static let autoSend = SearchAnchor("autoSend")
    static let keepClipboardContent = SearchAnchor("keepClipboardContent")
    static let smartPunctuation = SearchAnchor("smartPunctuation")
    static let pasteMethod = SearchAnchor("pasteMethod")
    static let appearance = SearchAnchor("appearance")
    static let appLanguage = SearchAnchor("appLanguage")
    static let recorderStyle = SearchAnchor("recorderStyle")
    static let liveTextDisplay = SearchAnchor("liveTextDisplay")
    static let hideDockIcon = SearchAnchor("hideDockIcon")
    static let launchAtLogin = SearchAnchor("launchAtLogin")
    static let automaticUpdates = SearchAnchor("automaticUpdates")
    static let showAnnouncements = SearchAnchor("showAnnouncements")
    static let checkForUpdates = SearchAnchor("checkForUpdates")
    static let exportSettings = SearchAnchor("exportSettings")
    static let importSettings = SearchAnchor("importSettings")
    static let diagnostics = SearchAnchor("diagnostics")

    // Audio
    static let microphoneMode = SearchAnchor("microphoneMode")
    static let microphone = SearchAnchor("microphone")
    static let inputChannel = SearchAnchor("inputChannel")
    static let startSound = SearchAnchor("startSound")
    static let stopSound = SearchAnchor("stopSound")
    static let muteAudioWhileRecording = SearchAnchor("muteAudioWhileRecording")
    static let pauseMediaWhileRecording = SearchAnchor("pauseMediaWhileRecording")
    static let resumeDelay = SearchAnchor("resumeDelay")

    // AI Models › Model Settings
    static let whisperPrompt = SearchAnchor("whisperPrompt")
    static let fillerWords = SearchAnchor("fillerWords")
    static let addSpaceAfterPaste = SearchAnchor("addSpaceAfterPaste")
    static let voiceActivityDetection = SearchAnchor("voiceActivityDetection")
    static let prewarmModel = SearchAnchor("prewarmModel")
    static let cloudTimeout = SearchAnchor("cloudTimeout")
    static let skipShortEnhancement = SearchAnchor("skipShortEnhancement")
    static let requestTimeout = SearchAnchor("requestTimeout")

    // Dictionary › Dictionary Settings
    static let quickAddToDictionary = SearchAnchor("quickAddToDictionary")
    static let autoLearnDictionary = SearchAnchor("autoLearnDictionary")
    static let aiReview = SearchAnchor("aiReview")
    static let exportDictionary = SearchAnchor("exportDictionary")
    static let importDictionary = SearchAnchor("importDictionary")

    // History › History Settings
    static let quickHistoryShortcut = SearchAnchor("quickHistoryShortcut")
    static let autoDeleteTranscripts = SearchAnchor("autoDeleteTranscripts")
    static let autoDeleteAudio = SearchAnchor("autoDeleteAudio")
}

/// Asks the row for `anchor` to show itself once its page or panel is on screen.
struct SearchHighlightRequest: Equatable {
    let anchor: SearchAnchor
    let token = UUID()
    let date = Date()

    /// A request nobody picked up (the row wasn't on screen) shouldn't flash much later.
    var isFresh: Bool {
        Date().timeIntervalSince(date) < 4
    }
}

extension View {
    /// Marks the row a search result lands on: it is scrolled to and outlined for a moment.
    func searchAnchor(_ anchor: SearchAnchor) -> some View {
        modifier(SearchAnchorModifier(anchor: anchor))
    }

    /// Lets search scroll this form or scroll view to a row further down.
    func searchScrollTarget() -> some View {
        modifier(SearchScrollTargetModifier())
    }
}

private enum SearchHighlightTiming {
    /// Long enough for the page to appear and a side panel to slide in.
    static let scrollDelay: Duration = .milliseconds(300)
    static let flashDelay: Duration = .milliseconds(500)
    static let hold: Double = 0.9
    static let fade: Double = 0.7
}

private struct SearchAnchorModifier: ViewModifier {
    let anchor: SearchAnchor

    @EnvironmentObject private var navigation: MainWindowNavigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var outlineOpacity = 0.0

    func body(content: Content) -> some View {
        content
            .id(anchor.rawValue)
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.accentColor.opacity(0.10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 2.5)
                    }
                    .padding(.horizontal, -6)
                    .padding(.vertical, -4)
                    .opacity(outlineOpacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onChange(of: navigation.searchHighlight, initial: true) { _, request in
                guard let request, request.anchor == anchor, request.isFresh else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: SearchHighlightTiming.flashDelay)
                    guard navigation.searchHighlight == request else { return }
                    navigation.searchHighlight = nil
                    flash()
                }
            }
    }

    private func flash() {
        outlineOpacity = 1
        if reduceMotion {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(SearchHighlightTiming.hold + SearchHighlightTiming.fade))
                outlineOpacity = 0
            }
        } else {
            withAnimation(.easeOut(duration: SearchHighlightTiming.fade).delay(SearchHighlightTiming.hold)) {
                outlineOpacity = 0
            }
        }
    }
}

private struct SearchScrollTargetModifier: ViewModifier {
    @EnvironmentObject private var navigation: MainWindowNavigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content
                .onChange(of: navigation.searchHighlight, initial: true) { _, request in
                    guard let request, request.isFresh else { return }
                    Task { @MainActor in
                        try? await Task.sleep(for: SearchHighlightTiming.scrollDelay)
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                            proxy.scrollTo(request.anchor.rawValue, anchor: .center)
                        }
                    }
                }
        }
    }
}
