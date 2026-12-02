import SwiftUI

/// Where a search result leads when opened.
enum AppSearchDestination: Hashable {
    case page(ViewType)
    /// The Dictionary page with its settings panel open.
    case dictionarySettings
    /// AI Models with its Model Settings panel open on a tab.
    case modelSettings(ModelSettingsSection)
    /// AI Models showing one part of the catalog.
    case modelCatalog(ModelCatalogScope)
    /// History with its settings panel open.
    case historySettings
    /// Modes with this mode's editor open.
    case mode(UUID)
    /// AI Models with this model's or provider's panel open.
    case model(ModelCatalogFocus)
    /// Dictionary on one of its tabs.
    case dictionaryTab(DictionarySettingsView.DictionarySection)
}

/// One setting or feature the sidebar search can find.
struct AppSearchResult: Identifiable, Hashable {
    let id: String
    let title: String
    /// Where it lives on its page ("Pasting", "Model Settings"); nil for the page itself.
    let section: String?
    let page: ViewType
    let destination: AppSearchDestination
    /// The row to scroll to and outline once there, if it can be pointed at.
    let anchor: SearchAnchor?
    let score: Int
}

/// What the user has set up that search can find besides settings: modes, models and
/// providers. Never transcripts or dictionary entries.
struct AppSearchLibrary {
    var modes: [ModeConfig] = []
    var models: [any TranscriptionModel] = []
    var providers: [ProviderDescriptor] = []
}

/// Searches VoiceInk's settings and features, plus the user's modes and models.
/// History and dictionary entries are never searched here.
enum AppSearchIndex {
    /// Matches for `query`, grouped by page in sidebar order and best match first within a page.
    static func results(for query: String, library: AppSearchLibrary = AppSearchLibrary()) -> [AppSearchResult] {
        let tokens = tokens(in: query)
        guard !tokens.isEmpty else { return [] }

        let pageOrder = ViewType.primaryItems + ViewType.secondaryItems
        let matches = (entries + entries(from: library)).compactMap { entry -> AppSearchResult? in
            guard let score = score(entry, tokens: tokens) else { return nil }
            return AppSearchResult(
                id: entry.id ?? "\(entry.page.rawValue)|\(entry.section ?? "")|\(entry.title)",
                title: entry.title,
                section: entry.section,
                page: entry.page,
                destination: entry.destination,
                anchor: entry.anchor,
                score: score
            )
        }

        return matches.sorted { lhs, rhs in
            let lhsPage = pageOrder.firstIndex(of: lhs.page) ?? .max
            let rhsPage = pageOrder.firstIndex(of: rhs.page) ?? .max
            if lhsPage != rhsPage { return lhsPage < rhsPage }
            // The page itself first, then the strongest matches.
            if (lhs.section == nil) != (rhs.section == nil) { return lhs.section == nil }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    /// Lower-cased, accent-free words of the query.
    static func tokens(in query: String) -> [String] {
        fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    // MARK: Matching

    /// Every token must appear in the title, section or keywords. Matches at the start of a
    /// word in the title rank highest.
    private static func score(_ entry: Entry, tokens: [String]) -> Int? {
        let title = fold(entry.title)
        let haystack = [title, fold(entry.section ?? ""), fold(entry.keywords)].joined(separator: " ")
        guard tokens.allSatisfy({ haystack.contains($0) }) else { return nil }

        let titleWords = title.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return tokens.reduce(0) { total, token in
            if title.hasPrefix(token) { return total + 6 }
            if titleWords.contains(where: { $0.hasPrefix(token) }) { return total + 4 }
            if title.contains(token) { return total + 2 }
            return total + 1
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    // MARK: Index

    private struct Entry {
        let title: String
        let section: String?
        let page: ViewType
        let keywords: String
        let destination: AppSearchDestination
        let anchor: SearchAnchor?
        /// Set for the user's own items, whose titles can repeat.
        let id: String?

        init(
            _ title: String,
            _ section: String?,
            _ page: ViewType,
            _ keywords: String = "",
            destination: AppSearchDestination? = nil,
            anchor: SearchAnchor? = nil,
            id: String? = nil
        ) {
            self.title = title
            self.section = section
            self.page = page
            self.keywords = keywords
            self.destination = destination ?? .page(page)
            self.anchor = anchor
            self.id = id
        }
    }

    /// The user's modes, models and providers, each pointing at where it lives.
    private static func entries(from library: AppSearchLibrary) -> [Entry] {
        var entries: [Entry] = []

        let yourModes = String(localized: "Your Modes")
        for mode in library.modes {
            entries.append(Entry(
                mode.name, yourModes, .modes, "mode",
                destination: .mode(mode.id),
                id: "mode-\(mode.id.uuidString)"
            ))
        }

        for model in library.models {
            entries.append(Entry(
                model.displayName, model.provider.rawValue, .models, "\(model.name) model transcription",
                destination: .model(focus(for: model, providers: library.providers)),
                id: "model-\(model.id.uuidString)"
            ))
        }

        let cloudProviders = String(localized: "Cloud Providers")
        for provider in library.providers {
            entries.append(Entry(
                provider.displayName, cloudProviders, .models, "provider api key connect",
                destination: .model(.provider(key: provider.providerKey)),
                id: "provider-\(provider.id)"
            ))
        }

        return entries
    }

    /// Where a transcription model opens: its own panel if local or custom, else its provider's.
    private static func focus(for model: any TranscriptionModel, providers: [ProviderDescriptor]) -> ModelCatalogFocus {
        if let custom = model as? CustomCloudModel {
            return .customTranscription(custom.id)
        }
        if let provider = providers.first(where: { descriptor in
            descriptor.transcriptionModels.contains { $0.name == model.name }
        }) {
            return .provider(key: provider.providerKey)
        }
        return .localModel(name: model.name)
    }

    /// Every page, plus the controls on it. Keywords are the other words people type for
    /// the same thing ("hotkey" for a shortcut, "um" for filler words).
    private static var entries: [Entry] {
        pages + settings + audio + models + dictionary + modes + history + other
    }

    private static var pages: [Entry] {
        [
            Entry(String(localized: "Dashboard"), nil, .dashboard, "home stats statistics insights streak words saved"),
            Entry(String(localized: "Modes"), nil, .modes, "power mode prompts context apps"),
            Entry(String(localized: "Transcribe"), nil, .transcribeAudio, "transcribe audio file video import upload"),
            Entry(String(localized: "History"), nil, .history, "transcripts recordings past"),
            Entry(String(localized: "Dictionary"), nil, .dictionary, "vocabulary words replacements spelling"),
            Entry(String(localized: "AI Models"), nil, .models, "transcription model whisper parakeet cloud local ai"),
            Entry(String(localized: "Audio"), nil, .audio, "microphone mic input sound"),
            Entry(String(localized: "Settings"), nil, .settings, "preferences options"),
            Entry(String(localized: "VoiceInk Pro"), nil, .license, "pro licence license key trial upgrade purchase"),
        ]
    }

    private static var settings: [Entry] {
        let shortcuts = String(localized: "Shortcuts")
        let additional = String(localized: "Additional Shortcuts")
        let pasting = String(localized: "Pasting")
        let interface = String(localized: "Interface")
        let general = String(localized: "General")
        let backup = String(localized: "Backup")
        return [
            Entry(String(localized: "Primary Shortcut"), shortcuts, .settings, "hotkey keyboard key record recording push to talk hold toggle", anchor: .primaryShortcut),
            Entry(String(localized: "Secondary Shortcut"), shortcuts, .settings, "hotkey keyboard key record recording second", anchor: .secondaryShortcut),
            Entry(String(localized: "Paste Last Transcription (Original)"), additional, .settings, "hotkey keyboard key shortcut", anchor: .pasteLastOriginal),
            Entry(String(localized: "Paste Last Transcription (Enhanced)"), additional, .settings, "hotkey keyboard key shortcut ai", anchor: .pasteLastEnhanced),
            Entry(String(localized: "Retry Last Transcription"), additional, .settings, "hotkey keyboard key shortcut redo again", anchor: .retryLastTranscription),
            Entry(String(localized: "Cancel Recording"), additional, .settings, "hotkey keyboard key shortcut escape esc stop", anchor: .cancelRecording),
            Entry(String(localized: "Auto Send"), pasting, .settings, "enter return submit send press", anchor: .autoSend),
            Entry(String(localized: "Keep Clipboard Content"), pasting, .settings, "copy clipboard restore delay after paste", anchor: .keepClipboardContent),
            Entry(String(localized: "Smart Punctuation"), pasting, .settings, "punctuation quotes dashes", anchor: .smartPunctuation),
            Entry(String(localized: "Paste Method"), pasting, .settings, "insert type typing output", anchor: .pasteMethod),
            Entry(String(localized: "Appearance"), interface, .settings, "dark light mode theme", anchor: .appearance),
            Entry(String(localized: "Language"), interface, .settings, "app language localization translate", anchor: .appLanguage),
            Entry(String(localized: "Recorder Style"), interface, .settings, "mini notch overlay window recorder", anchor: .recorderStyle),
            Entry(String(localized: "Live Text Display"), interface, .settings, "live transcript streaming preview realtime", anchor: .liveTextDisplay),
            Entry(String(localized: "Hide Dock Icon"), general, .settings, "menu bar only dock", anchor: .hideDockIcon),
            Entry(String(localized: "Launch at Login"), general, .settings, "startup open login boot", anchor: .launchAtLogin),
            Entry(String(localized: "Show Announcements"), general, .settings, "news announcements", anchor: .showAnnouncements),
            Entry(String(localized: "Check for Updates"), general, .settings, "update version upgrade", anchor: .checkForUpdates),
            Entry(String(localized: "Automatically Check for Updates"), general, .settings, "update version upgrade automatic background", anchor: .automaticUpdates),
            Entry(String(localized: "Reset Onboarding"), general, .settings, "introduction welcome setup", anchor: .checkForUpdates),
            Entry(String(localized: "Export Settings"), backup, .settings, "backup save export", anchor: .exportSettings),
            Entry(String(localized: "Import Settings"), backup, .settings, "backup restore import", anchor: .importSettings),
            Entry(String(localized: "Diagnostics"), String(localized: "Diagnostics"), .settings, "logs debug support report", anchor: .diagnostics),
        ]
    }

    private static var audio: [Entry] {
        let input = String(localized: "Audio Input")
        let sounds = String(localized: "Recording Sounds")
        let behavior = String(localized: "Recording Behavior")
        return [
            Entry(String(localized: "Microphone Mode"), input, .audio, "microphone mic selected priority", anchor: .microphoneMode),
            Entry(String(localized: "Microphone"), input, .audio, "input device mic airpods", anchor: .microphone),
            Entry(String(localized: "Priority Order"), input, .audio, "microphone mic fallback devices order", anchor: .microphoneMode),
            Entry(String(localized: "Input Channel"), input, .audio, "channel microphone mic", anchor: .inputChannel),
            Entry(String(localized: "Start Sound"), sounds, .audio, "sound chime beep feedback", anchor: .startSound),
            Entry(String(localized: "Stop Sound"), sounds, .audio, "sound chime beep feedback", anchor: .stopSound),
            Entry(String(localized: "Mute Audio While Recording"), behavior, .audio, "mute system silence sound", anchor: .muteAudioWhileRecording),
            Entry(String(localized: "Pause Media While Recording"), behavior, .audio, "music playback media pause", anchor: .pauseMediaWhileRecording),
            Entry(String(localized: "Resume Delay"), behavior, .audio, "media music resume", anchor: .resumeDelay),
        ]
    }

    private static var models: [Entry] {
        let modelSettings = String(localized: "Model Settings")
        let transcription: AppSearchDestination = .modelSettings(.transcription)
        let enhancement: AppSearchDestination = .modelSettings(.enhancement)
        return [
            Entry(String(localized: "Remove Filler Words"), modelSettings, .models, "filler word removal um uh like erm", destination: transcription, anchor: .fillerWords),
            Entry(String(localized: "Add Filler Word"), modelSettings, .models, "filler word removal um uh", destination: transcription, anchor: .fillerWords),
            Entry(String(localized: "Whisper Prompt"), modelSettings, .models, "prompt vocabulary hint whisper language", destination: transcription, anchor: .whisperPrompt),
            Entry(String(localized: "Add Space After Paste"), modelSettings, .models, "space trailing paste", destination: transcription, anchor: .addSpaceAfterPaste),
            Entry(String(localized: "Voice Activity Detection (VAD)"), modelSettings, .models, "vad silence voice detection", destination: transcription, anchor: .voiceActivityDetection),
            Entry(String(localized: "Prewarm model (Experimental)"), modelSettings, .models, "prewarm wake sleep load faster", destination: transcription, anchor: .prewarmModel),
            Entry(String(localized: "Cloud Transcription Timeout"), modelSettings, .models, "timeout cloud batch transcription", destination: transcription, anchor: .cloudTimeout),
            Entry(String(localized: "Skip short transcriptions"), modelSettings, .models, "enhancement minimum words short skip", destination: enhancement, anchor: .skipShortEnhancement),
            Entry(String(localized: "Request Timeout"), modelSettings, .models, "enhancement timeout retry fail", destination: enhancement, anchor: .requestTimeout),
            Entry(String(localized: "Local Models"), nil, .models, "offline download whisper parakeet ollama", destination: .modelCatalog(.local)),
            Entry(String(localized: "Cloud Providers"), nil, .models, "api key provider connect openai groq deepgram elevenlabs", destination: .modelCatalog(.cloud)),
            Entry(String(localized: "Transcription Models"), nil, .models, "speech to text stt", destination: .modelCatalog(.transcription)),
            Entry(String(localized: "Enhancement Models"), nil, .models, "llm ai rewrite", destination: .modelCatalog(.enhancement)),
            Entry(String(localized: "Custom Models"), nil, .models, "custom endpoint model", destination: .modelCatalog(.custom)),
        ]
    }

    private static var dictionary: [Entry] {
        let dictionarySettings = String(localized: "Dictionary Settings")
        return [
            Entry(String(localized: "Vocabulary"), nil, .dictionary, "words names terms spelling", destination: .dictionaryTab(.spellings)),
            Entry(String(localized: "Word Replacements"), nil, .dictionary, "replace replacement abbreviation", destination: .dictionaryTab(.replacements)),
            Entry(String(localized: "Auto-Learn Dictionary"), dictionarySettings, .dictionary, "auto learn corrections", destination: .dictionarySettings, anchor: .autoLearnDictionary),
            Entry(String(localized: "AI review"), dictionarySettings, .dictionary, "auto learn review suggestions", destination: .dictionarySettings, anchor: .aiReview),
            Entry(String(localized: "Quick Add to Dictionary"), dictionarySettings, .dictionary, "shortcut hotkey add word", destination: .dictionarySettings, anchor: .quickAddToDictionary),
            Entry(String(localized: "Export Dictionary"), dictionarySettings, .dictionary, "backup export", destination: .dictionarySettings, anchor: .exportDictionary),
            Entry(String(localized: "Import Dictionary"), dictionarySettings, .dictionary, "backup import", destination: .dictionarySettings, anchor: .importDictionary),
        ]
    }

    private static var modes: [Entry] {
        let modeSettings = String(localized: "Mode Settings")
        return [
            Entry(String(localized: "Add New Mode"), nil, .modes, "create mode"),
            Entry(String(localized: "AI Enhancement"), modeSettings, .modes, "enhance rewrite ai polish"),
            Entry(String(localized: "Prompt"), modeSettings, .modes, "instructions template enhancement"),
            Entry(String(localized: "Context Awareness"), modeSettings, .modes, "selected text clipboard screen context"),
            Entry(String(localized: "Paragraph breaks"), modeSettings, .modes, "formatting paragraphs text formatting"),
            Entry(String(localized: "Zoom Polishing"), modeSettings, .modes, "zoom polish"),
            Entry(String(localized: "Real-time"), modeSettings, .modes, "realtime streaming live transcription"),
            Entry(String(localized: "Set as default"), modeSettings, .modes, "default mode"),
        ]
    }

    private static var history: [Entry] {
        let historySettings = String(localized: "History Settings")
        return [
            Entry(String(localized: "Auto-delete Transcript History"), historySettings, .history, "delete cleanup retention privacy", destination: .historySettings, anchor: .autoDeleteTranscripts),
            Entry(String(localized: "Auto-delete Audio Files"), historySettings, .history, "delete cleanup recordings storage", destination: .historySettings, anchor: .autoDeleteAudio),
            Entry(String(localized: "Open Quick History"), historySettings, .history, "shortcut hotkey quick history", destination: .historySettings, anchor: .quickHistoryShortcut),
        ]
    }

    private static var other: [Entry] {
        [
            Entry(String(localized: "Manage License"), nil, .license, "license licence key activate deactivate"),
        ]
    }
}
