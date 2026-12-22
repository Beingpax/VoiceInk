# Editable configuration

VoiceInk loads `config.jsonc` at startup and automatically saves preferences changed
in the app. The first launch creates the file from the existing preferences and
dictionary. Open **Settings > Portable Configuration > Show in Finder** to find
the file used by your build.

The standard app uses `$XDG_CONFIG_HOME/voiceink/config.jsonc`. When
`XDG_CONFIG_HOME` is unset, empty or relative, the base directory is `~/.config`.
This follows https://specifications.freedesktop.org/basedir/latest/.

Development builds keep their existing isolation:

- Debug (`VoiceInk Dev.app`): `$XDG_CONFIG_HOME/voiceink/dev/config.jsonc`.
- `LOCAL_BUILD` (`make local`): `$XDG_CONFIG_HOME/voiceink/local/config.jsonc`.
- Standard Release: `$XDG_CONFIG_HOME/voiceink/config.jsonc`.

Each path uses the same `~/.config` fallback. Finder launches inherit the login
session's environment, not variables set only in a terminal shell. The path shown
in Settings is authoritative for the running process.

## Edit or move your settings

1. Quit VoiceInk before editing or replacing its configuration file.
2. Edit the generated file, or copy it to another machine's matching configuration
   path. JSONC accepts `//` and `/* ... */` comments and trailing commas. Use UTF-8.
3. Reopen VoiceInk. It validates the file before applying the preferences and
   dictionary, then initializes the model, mode and shortcut services.

On a new machine, local permissions and setup still apply. If the file provides
`modeConfigurationsV2` (including an empty list), onboarding skips its starter-mode
demonstrations and retains your modes, shortcuts, default and active selection.

The file uses schema version `1`. A small configuration can contain only the
preferences you want to override:

```jsonc
{
  "schemaVersion": 1,
  "preferences": {
    // Ordered explicit languages; this takes precedence over SelectedLanguage.
    "SelectedLanguages": ["es", "en"],
    "IsVADEnabled": true,
    "AppendTrailingSpace": true,
    "IsTextFormattingEnabled": true,
    "restoreClipboardAfterPaste": true,
    "clipboardRestoreDelay": 2,
  },
}
```

Omitted preferences retain their current values. A preference set to `null`
removes its saved override so the app's normal default applies. An omitted
`dictionary` leaves the current dictionary alone. When `dictionary` is present,
its `sections`, `vocabulary` and `replacements` lists describe the complete desired
dictionary; empty lists intentionally clear those entries. Loading updates existing
entries in place where their identities match and commits dictionary changes in one
SwiftData save. History and recordings are unaffected.
An app dictionary edit writes the complete dictionary, even if the original file
omitted it. Editing a map such as `CustomLanguagePrompts` also saves that entire
preference, retaining its other entries.

```jsonc
{
  "schemaVersion": 1,
  "dictionary": {
    "sections": [{
      "id": "65C07CF6-82C1-43D1-990F-A0D919B6632E",
      "name": "Technology",
      "description": "Product and framework names",
    }],
    "vocabulary": [{
      "term": "VoiceInk",
      "sectionID": "65C07CF6-82C1-43D1-990F-A0D919B6632E",
      "soundsLike": ["voice ink", "voicing"],
    }],
    "replacements": [{
      "sources": ["voice ink", "vois ink"],
      "replacement": "VoiceInk",
    }],
  },
}
```

Generated dictionary entries also include `addedAt` (Unix time in seconds), and
replacement rules include their `id`. Keep these fields when moving a file between
machines. They are optional when adding entries by hand. Vocabulary membership
references section UUIDs; replacement sources are separate phrases, without commas.
A term's optional `soundsLike` lists spellings a transcript may show instead; AI
enhancement uses them to restore the term, while transcription and word replacements
ignore them. An omitted, `null` or empty `soundsLike` means the term has none, and
generated files include it only when nonempty. Spellings must be nonempty, comma-free,
unique ignoring case and different from their term, with at most 16 spellings of up
to 64 characters each.
Duplicate identities and duplicate sources within one rule are rejected. Legacy
rules sharing sources or forming cycles are preserved and use the app's existing
ordered replacement behavior. Replacement targets trim surrounding whitespace and
normalize Unicode on both insertion and update.

## Included preferences

The `preferences` object uses the app's existing preference names. Stored JSON
archives appear as editable objects and arrays, not Base64 strings. Start with the
generated file to keep the complete structure and stable UUIDs.

- **Speech models:** `CurrentTranscriptionModel`, `SelectedLanguages`,
  `SelectedLanguage`, `IsVADEnabled`, `CustomLanguagePrompts`,
  `CloudTranscriptionTimeout`, `PrewarmModelOnWake`, `UnloadModelWhenIdle`,
  `UnloadModelIdleMinutes` (5, 15, 30 or 60; other values are rejected) and text
  formatting. Keep the generated provider-qualified model selection key.
- **Enhancement:** provider-specific `SelectedModel` and `CustomModelID` values,
  `selectedAIProvider`, `customPrompts`, `customCloudModels`, `customAIProviders`,
  Ollama endpoint/model, Local CLI command/template/timeout, short-enhancement
  settings, request timeout/retry and filler words. `promptFormatVersion` records
  the format of `customPrompts`; a file with prompts but without it is treated as
  older, so its prompts are updated at startup. Without `customPrompts` it is ignored.
- **Modes:** `modeConfigurationsV2` includes names, icons, enabled/default state,
  app/URL/word triggers, prompts, speech and enhancement selections, languages,
  realtime settings, context capture and output commands. `activeConfigurationId`
  retains the selected mode. `userAddedEmojis` retains custom icons.
- **Audio:** input mode, saved microphone UID/model UID, `prioritizedDevices`
  including microphone/application requirements, per-device input channels, recording sound selections,
  mute/pause preferences, `isPauseBrowserMediaEnabled` (Also Pause the Browser,
  which applies only with Pause Media) and resume delay. Loading the file does not
  request the System Audio Recording permission; allow it in Audio settings.
  Temporary microphone overrides remain temporary.
- **Shortcuts:** primary/secondary selections and recording modes, plus
  `Shortcut_<action>` and `Shortcut_mode_<UUID>` objects. `_cleared` flags preserve
  explicitly cleared shortcuts. Bindings use the editor's typing/reserved-key
  restrictions; conflicts are checked against the final settings, including
  unchanged shortcuts omitted from the file and bindings restored by legacy mode
  migration. Keep the exact generated key names: mode shortcut UUIDs must use
  uppercase letters. Lowercase and mixed-case aliases are rejected before loading.
  Set `Shortcut_mode_<UUID>_cleared` to `true` to disable a mode shortcut. Setting
  its binding or clear flag to `null` removes the current override, allowing an
  older profile's legacy binding or flag to return during migration.
  `Shortcut_rawRecording` binds Dictate Without Processing. It is absent by
  default (unbound), records in the primary shortcut's mode and must not
  conflict with any other binding; set it to `null` with
  `Shortcut_rawRecording_cleared` set to `true` to unbind it.
- **Other settings:** appearance/language, Dock/menu-bar visibility, recorder
  style/live text, paste method and original target, clipboard restoration,
  smart punctuation and remote push command, Auto Send, Auto Learn and its
  minimum corrections, automatic vocabulary correction, names on screen (`UseScreenNamesInVocabulary`), dictionary sorting, retention preferences, automatic update checks, announcements and playback rate.
- **Labs:** one `labs.<feature>` boolean per feature listed in the Labs page,
  `false` until you turn it on.
- **Meetings:** `MeetingsOutputFolder` (an absolute folder path for transcripts;
  remove it for the default) and `MeetingsShowsRecordingIndicator`.

The supported names and value types are defined in
`VoiceInk/Infrastructure/Persistence/Configuration/ConfigurationPreferences.swift`.
Unknown preference names and unsupported schema versions are rejected rather than
silently ignored. The retired Auto Learn provider, model and review schedule names
are still accepted and ignored; saves leave them in place, so delete them by hand.
The same applies to a `labs.<feature>` name whose feature has left Labs.

API keys remain in Keychain and must be configured separately on another machine.
The file does not contain downloaded models, custom sound files, History, audio,
statistics, permissions, login-item registration, onboarding progress or transient
window state. Model and provider definitions do not download models or establish
provider credentials. User-written prompts, endpoints and shell commands are saved
as entered, so review their contents before publishing a configuration file.

## Saving and recovery

Changes from the app are coalesced over 350 ms and flushed on normal termination.
Files are replaced atomically with owner-only read/write permissions. Symbolic
links are followed so an existing dotfiles link remains in place.
Shortcut conflicts also prevent automatic saving, including first-file creation;
an existing valid file remains untouched if the stored bindings become incompatible.

Unchanged content is not rewritten. Updates preserve comments and formatting
around unchanged values and inside objects whose existing members remain. A list
whose length changes, or an object whose members are removed, is serialized again;
comments inside that replaced value are not retained. Put durable notes beside the
containing preference or section.

If the file is changed or deleted while VoiceInk is open, saving pauses and Settings
shows an error. Quit and reopen to load the external version. External changes are
not hot-reloaded during a recording. Invalid or unreadable files remain untouched;
the app uses its existing preferences and shows the error at launch and in Settings.
Fix the file and reopen to resume saving. An unavailable persistent store also
disables configuration syncing so an in-memory fallback cannot overwrite the file.

The existing manual **Backup** import/export remains available. Its format is
separate from this configuration schema.

## Codex enhancement

1. Install Codex CLI 0.177.4 on your login PATH and run `codex login`. VoiceInk uses
   the CLI's file-backed sign-in. Keychain-only CLI sessions and credentials
   supplied solely through environment variables are unsupported.
2. In **Models > Enhancement Models > Local > Codex**, click **Check Connection**.
   Local refers to the CLI process. **OpenAI receives the final prompt, transcript,
   and the vocabulary and context the prompt uses.** Existing History rules still
   apply. A connection check sends no dictation.
3. In **Modes**, enable AI Enhancement and explicitly select **Codex**, a model
   and a prompt. Check which variables the prompt uses: selected text, clipboard,
   screen and vocabulary are sent only when it names them.
   A copy of a Codex mode starts with enhancement off and no provider or model.
   Checking the connection leaves the current provider and CLI commands alone.

The following entries belong in `preferences`. Each mode retains its own
`selectedAIProvider` and `selectedAIModel`. The default model applies to new
selections. Reasoning and Fast apply across Codex modes.

```jsonc
{
  "CodexSelectedModel": "gpt-6-luna",
  "CodexReasoningEffort": "low",
  "CodexFast": false
}
```

With no overrides VoiceInk prefers gpt-6-luna, then the first compatible text
model. Automatic reasoning prefers low, then the model default or first supported
effort. Fast requests priority service and can increase usage. Refresh the catalog
after changing accounts or updating Codex. If an explicit selection is
unavailable, choose a supported combination. A failed enhancement follows the
usual failure and original-text fallback path. VoiceInk sends one `turn/start` and
applies the enhancement timeout. The CLI can retry transport failures internally.

VoiceInk starts `codex app-server --stdio` in an empty working directory with a
private temporary home. The CLI uses links to its login file and shared refresh
lock under `CODEX_HOME` (normally `~/.codex`). The CLI can refresh its login as
usual. VoiceInk does not read, copy or serialize the credentials. Personal project
instructions, MCP configuration and plugins are excluded. The CLI must report an
ephemeral read-only thread, no sandbox network access, no instruction sources and
no interactive approvals. VoiceInk removes model-supplied tools from a private
copy of the CLI catalog, disables tool features, requires an empty environment
list and refuses server requests. This assumes a trusted CLI executable. A
read-only policy alone permits file reads.

Dictate Without Processing skips Codex entirely. Other recordings can prepare an
empty thread. Only the final enhancement starts inference. Concurrent recordings
use separate processes. One process can stay warm for five idle minutes. Each
dictation starts a new thread. Quitting closes owned processes. Only CLI 0.177.4
is accepted because tool registration depends on the exact build. After a CLI
upgrade, use another provider until the new version's effective tool list has been
verified.

For an optional live check, prefix the Xcode test command in `AGENTS.md` with
`TEST_RUNNER_VOICEINK_CODEX_REPORT=/tmp/voiceink-codex-report.txt` and select
`-only-testing:VoiceInkTests/CodexLiveTests`. This uses the signed-in account,
including one priority request. It sends synthetic text only and measures the
enhancement call after a simulated wait, excluding microphone, ASR and delivery.

## Dictation editing by mode

In Modes, expand Transcription Formatting to enable Smart cleanup or Spoken
code. Both run locally before saved replacements. Turn off AI Enhancement for
a local cleanup pass without an enhancement provider. Dictate Without Processing
bypasses these controls. The optional `editing` object in each
`modeConfigurationsV2` entry contains all four fields.

```json
{
  "smart": true,
  "code": true,
  "correctionCue": "rectifico",
  "cursorContext": false
}
```

Omit the object to keep these features off. Smart cleanup uses conservative
English and Spanish rules for hesitation sounds and repeated function words.
It recognizes Spanish times such as “a las tres y media” and a configured cue
between two weekdays in English or Spanish, or between two integers. AI Enhancement can apply the cue to
more general revisions. Spoken code recognizes forms such as “user underscore
id”, “src barra main punto swift” and “use state”. Check the result before
using a command or file path.

Under AI Enhancement, expand Context Awareness to enable Text around cursor.
This shares up to 160 UTF-16 units on each side of the selection with the
mode's provider. It needs Accessibility access, the original app as the pinned
paste target and a supported editable field. VoiceInk excludes the selection
from these ranges. Selected Text, Clipboard and screen capture are independent
settings. Only the initial request receives the excerpt. History and follow-ups
keep the prompt without it. VoiceInk Refine does not receive cursor text.

## Recover and compare

A failed paste-mode dictation can offer a floating recovery panel for two
minutes or until the next recording. Retry uses the original recognition
model if it accepts saved audio. For streaming-only Cartesia, choose a local model. Retry AI uses the original transcript without
the captured field context. Change Model runs local recognition on the saved
audio. Copy or paste a recovered result explicitly. A posted or partially
posted paste disables another paste from the panel. With Remote Typing,
use Copy for multiline results to avoid submitting a line with Return.

In History, open an entry with retained audio and choose Compare Models.
Select at least two local models. Apple Speech requires a downloaded locale.
Compare Models uses streaming for Parakeet Unified, labeled “streaming” in
the picker and results. Its text, timing and word error rate can differ from
batch transcription. This does not change the mode used for dictation or retries.
Starting dictation interrupts an active local trial at a supported cancellation boundary. Wait for dictation to finish
before comparing again. You can choose a language and provide a
reference transcript. Timings include queueing and loading. Memory measures
the entire app after each run. Word error rate counts substitutions, insertions
and deletions divided by the reference word count, ignoring case and punctuation.
The word comparison skips inputs above four million word pairs. The changes
list compares each output with the first successful result and skips pairs above
1,200 words combined. Closing the comparison discards its results.
