import SwiftUI

struct SearchAnchor: Hashable {
    let rawValue: String

    private init(_ rawValue: String) {
        self.rawValue = rawValue
    }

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
    static let activeMicrophoneDisplay = SearchAnchor("activeMicrophoneDisplay")
    static let hideDockIcon = SearchAnchor("hideDockIcon")
    static let launchAtLogin = SearchAnchor("launchAtLogin")
    static let automaticUpdates = SearchAnchor("automaticUpdates")
    static let showAnnouncements = SearchAnchor("showAnnouncements")
    static let checkForUpdates = SearchAnchor("checkForUpdates")
    static let resetOnboarding = SearchAnchor("resetOnboarding")
    static let exportSettings = SearchAnchor("exportSettings")
    static let importSettings = SearchAnchor("importSettings")
    static let diagnostics = SearchAnchor("diagnostics")

    static let microphoneMode = SearchAnchor("microphoneMode")
    static let microphone = SearchAnchor("microphone")
    static let inputChannel = SearchAnchor("inputChannel")
    static let startSound = SearchAnchor("startSound")
    static let stopSound = SearchAnchor("stopSound")
    static let muteAudioWhileRecording = SearchAnchor("muteAudioWhileRecording")
    static let pauseMediaWhileRecording = SearchAnchor("pauseMediaWhileRecording")
    static let resumeDelay = SearchAnchor("resumeDelay")

    static let whisperPrompt = SearchAnchor("whisperPrompt")
    static let fillerWords = SearchAnchor("fillerWords")
    static let addSpaceAfterPaste = SearchAnchor("addSpaceAfterPaste")
    static let voiceActivityDetection = SearchAnchor("voiceActivityDetection")
    static let prewarmModel = SearchAnchor("prewarmModel")
    static let cloudTimeout = SearchAnchor("cloudTimeout")
    static let skipShortEnhancement = SearchAnchor("skipShortEnhancement")
    static let requestTimeout = SearchAnchor("requestTimeout")

    static let quickAddToDictionary = SearchAnchor("quickAddToDictionary")
    static let screenVocabulary = SearchAnchor("screenVocabulary")
    static let autoLearnDictionary = SearchAnchor("autoLearnDictionary")
    static let aiReview = SearchAnchor("aiReview")
    static let exportDictionary = SearchAnchor("exportDictionary")
    static let importDictionary = SearchAnchor("importDictionary")

    static let quickHistoryShortcut = SearchAnchor("quickHistoryShortcut")
    static let autoDeleteTranscripts = SearchAnchor("autoDeleteTranscripts")
    static let autoDeleteAudio = SearchAnchor("autoDeleteAudio")
}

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
    func searchAnchor(_ anchor: SearchAnchor) -> some View {
        modifier(SearchAnchorModifier(anchor: anchor))
    }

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
                RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous)
                    .fill(AppTheme.Accent.fill)
                    .overlay {
                        RoundedRectangle(cornerRadius: AppTheme.Radius.medium, style: .continuous)
                            .strokeBorder(AppTheme.Accent.primary, lineWidth: 2.5)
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
