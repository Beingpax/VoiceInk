# VoiceInk OKLabs fork

`kossoy/VoiceInk` is [Beingpax/VoiceInk](https://github.com/Beingpax/VoiceInk) plus a small fork
layer: an ElevenLabs Scribe v2 Realtime engine ported from voxtype, verbatim-output defaults, a
managed mode, Developer ID builds on GitHub Actions, and no Sparkle.

## Map

| Path | What |
|---|---|
| `VoiceInk/OKLabs/ScribeCore/` | Scribe engine, Foundation only: framing, segmenter, commit ledger, keyterms, URL/wire format, `ScribeLiveSession` |
| `VoiceInk/OKLabs/*.swift` | app side: `ScribeRealtimeProvider`, `ManagedSettings`, `FailureNotice`, `OKLabsSettings`, keyterms file |
| `#if OKLABS` hooks in upstream files | `UpdaterViewModel`, `VoiceInk.swift`, `ElevenLabsProvider`, `CustomVocabularyService`, `StreamingTranscriptionService`, `TranscriptionSession`, `TranscriptionPipeline`, `TranscriptionOutputFilter`, `CursorPaster`, `AudioFileTranscriptionService`, `AudioFileTranscriptionManager` |
| `Package.swift`, `Tests/ScribeCoreTests`, `Tests/ScribeBenchKitTests`, `Tests/OKLabsVocabularyTests`, `Tests/OKLabsUpdaterTests` | `swift test`: unit tests, mock WebSocket scenarios, and production vocabulary/updater fork regressions |
| `.oklabs/scribe-bench/` | `scribe-bench`, the real-voice harness (aggregate numbers only) |
| `.oklabs/ci/` | keychain, archive, notarize, package, bench, sync and Telegram notify scripts |
| `.github/workflows/oklabs-*.yml` | `oklabs-test`, `oklabs-release`, `oklabs-sync`, `oklabs-autoresolve-pr`, `oklabs-verify-release` |

Branches: `upstream` mirrors Beingpax `main`; `main` preserves OKLabs history and merges upstream updates.

## Flows

Meeting mode captures other apps through ScreenCaptureKit and the microphone through
AVAudioEngine voice processing. The microphone path requests acoustic echo cancellation;
it does not silently fall back to raw capture if initialization fails. Minimum ducking
reduces the effect on other apps' playback volume, but does not guarantee unchanged volume.
A microphone route/format change stops the recording with a visible error instead of
continuing with only system audio. Start a new recording after selecting the desired route.
Saved audio and transcript history are unchanged.

Speaker separation: after Stop, once every chunk is transcribed, the system-audio track
("Others") is diarized on this Mac with FluidAudio's offline pipeline (pyannote segmentation,
WeSpeaker embeddings, VBx clustering; `MeetingRuntime/MeetingDiarizer.swift`). The saved
system chunks are stitched with 0.5 s silences and the turns mapped back to the session clock
(`diarization.json` beside `session.json`; cluster IDs and times only, no voice embeddings).
Each line takes the voice that covers most of it and shows "Speaker N" until named. Clicking
a speaker renames that voice everywhere or names only that line; names live in `session.json`
(schema 2) and survive "Detect Speakers Again". Precedence, strongest first: the user's name
for the line, the user's name for the voice, complete meeting-app cues for the line, the
voice's cue majority (`MeetingSpeakerNaming`, fed by the Teams Accessibility observer below),
Speaker N, Others. The microphone is always Me. Models download once from Hugging Face into
FluidAudio's model cache; nothing else leaves the Mac. Older meetings: open one and use
Detect Speakers. Measure on a saved meeting without the app: `.oklabs/diarization-bench`. Off switch:
`defaults write com.prakashjoshipax.VoiceInk OKLabsMeetingSpeakerDiarization -bool NO`.

Teams speaker names (`MeetingSystem/TeamsSpeakerObserver.swift`, on by default): while a meeting
records, VoiceInk reads Teams desktop's Accessibility tree at 4 Hz, read-only. The purple border
of the active speaker's tile (main call window in front) or the compact view's "<Name> is
speaking" label become speaker cues on the session clock, and the voice clusters take the
majority name. Measured on live calls: 97% of the call named with the main window in front,
compact view alone 2%. The user's own tile is ignored. Details and captures:
`.oklabs/meeting-probe/LIVE-CALL.md`. Off switch:
`defaults write com.prakashjoshipax.VoiceInk oklabs.meeting.teamsSpeakerObserver -bool NO`.
It needs the FluidAudio `Diarizer` package trait in `project.pbxproj` (fork contract):
with `traits = ( )` Xcode 26+ compiles FluidAudio without its diarizer.

Optional cloud refinement ("Refine with ElevenLabs" in the meeting window; persisted as
`oklabs.meeting.scribeDiarization`, unset = on when an ElevenLabs key is configured): after the
local pass succeeds, the same stitched system track is uploaded once to `scribe_v3` with
`diarize=true` and word timestamps (`MeetingRuntime/MeetingScribeDiarizer.swift`,
`ScribeCore/ScribeDiarization.swift`; the API takes files under 5 GB and splits long audio
itself, so one request keeps `speaker_id` consistent). Each cloud speaker is mapped to the local
cluster it overlaps most (over 60 % of its time, at least 2 s; otherwise ignored). The cloud
words then (a) give a voice to lines the local pass left without one (one mapped voice holds at
least 60 % of the line's words) and (b) split a line between two voices by word, aligning the
line's own text to the cloud words (at least half aligned; each of the two voices at least 25 %
and 3 words; stray words join their neighbours). Local cluster IDs, Speaker N numbering, user
names and meeting-app cue names stay authoritative; a per-line user name keeps the line whole.
Raw cloud words with speaker labels go to `diarization-scribe.json` beside `diarization.json`
(no audio, no embeddings); exports show a split line as one entry per voice, and
`transcript.json` adds `parts`. It never blocks Stop; on failure the local result stays.
The log (`OKLabsMeetingScribe`) records the billed minutes (stitched track incl. 0.5 s gaps).
Measure on a saved meeting: `swift run meeting-scribe-bench <session-dir> <fluid-turns.json>`,
with the turns from `DIARIZATION_BENCH_TURNS=<file>` and `.oklabs/diarization-bench`.

After a capture change, measure echo reduction using speech played by another app through
the real speaker route, then check local-only speech, double talk, headphones, pause/resume,
and stop. Confirm the system track remains present and local words survive overlap.
Unit tests or `isVoiceProcessingEnabled` alone do not prove a working playback reference.

For a local build with the normal app identity and existing settings, run
`bash .oklabs/build-local.sh`. It selects a single Developer ID Application
certificate (or Apple Development as a fallback), uses Release with LOCAL_BUILD
and OKLABS, strips the upstream Sparkle feed from the built bundle, verifies the
signature and prints the app path. It never installs, launches or publishes.
No ad-hoc fallback is used: stable signing avoids changing the app's identity on
every rebuild. Override the certificate with `OKLABS_LOCAL_SIGNING_IDENTITY` or
the output/DerivedData paths with `OKLABS_LOCAL_OUTPUT_DIR` and
`OKLABS_LOCAL_DERIVED_DATA`. The local entitlements keep iCloud disabled; the
existing fork preferences, model directory and LOCAL_BUILD Keychain service are
preserved. macOS may request permission once when switching from an ad-hoc build.

- **Test** (`oklabs-test.yml`, every push except `main`, `upstream` and the sync candidate): local-Git sync
  and fork-contract regression scenarios on Linux, `swift test`
  and an unsigned arm64 app compile with `LOCAL_BUILD OKLABS` on standard `macos-26-intel` runners.
- **Release** (`oklabs-release.yml`, push to `main` or manual; a push that touches only docs,
  `oklabs-sync.yml`, `sync.sh` or `notify.sh` does not release): runs the tests, then on a
  standard GitHub-hosted `macos-26-intel` runner builds whisper.cpp (pinned tag, macOS slice), archives with
  `LOCAL_BUILD OKLABS` and the local entitlements, exports with Developer ID, checks every nested
  signature, notarizes and staples the app and the DMG, signs and notarizes `scribe-bench`, and
  publishes `oklabs-<upstream version>-<run>` as the latest release with `VoiceInk-oklabs.zip`,
  `VoiceInk-oklabs.dmg`, `scribe-bench-macos-arm64.zip` and `SHA256SUMS`. Version:
  `<upstream>+oklabs.<UTC yyyymmddHHMM>.<sha7>`, build `<upstream build>.<run>`.
  `OKLABS_PRODUCT_ARCHS=arm64` scopes the architecture override to the app and RefineXPC
  Release targets. Swift package dependencies retain their normal architectures, and build-time
  macros run natively on the host. App and XPC binaries must each contain only arm64.
  Keep the custom architecture default next to `ARCHS`, away from upstream version metadata.
  Intel runners smoke-test a separate native `scribe-bench --help` executable; the published
  harness remains arm64.
  Keep the input file before the variadic architecture list: `lipo "$binary" -verify_arch arm64`.
  Release version metadata is read from the unique app Release configuration, independently of
  project-file key order.
- **Release heal** (`oklabs-release-heal.yml`, `workflow_run` after every failed `oklabs-release`):
  fetches the failed attempt's jobs and log and lets `.oklabs/ci/release_heal.py` decide. A known
  transient failure before publish (runner offline, Apple CloudKit/notary blip, HTTP 5xx, `hdiutil`
  busy, runner lost or no log) re-runs the failed jobs, up to attempt 3; the re-run publishes
  `oklabs-<version>-<run>-a<attempt>` and announces it as usual. A failed download check after
  publish dispatches the no-build `oklabs-verify-release` for that tag; nothing published is ever
  rebuilt. A real verdict (Swift compile error, failed tests, notary `Invalid`/`Rejected`, fork
  contract), an unknown failure, used-up attempts or a newer push on another commit get no re-run.
  Every decision is one Telegram follow-up. The workflow runs from the default branch, so a failed
  commit cannot change its own healing. `package.sh` also retries `stapler`/`spctl`, which ask
  Apple over the network. New transient signatures go into `TRANSIENT_PATTERNS` with a test in
  `.oklabs/ci/tests/test_release_heal.py`. To reuse in another repo, copy both files and adjust
  the workflow name and the publish/verify step names in `release_heal.py`.
- **Sync** (`oklabs-sync.yml`, nightly 01:17 UTC or manual): fetches Beingpax `main`; if it moved,
  merges it with existing fork history and pushes **only `oklabs/upstream-sync`**. Before touching
  `main` or the `upstream` mirror, it checks fork contracts, runs the regression and Swift tests,
  and compiles the actual app. Only the exact tested candidate SHA can then advance `upstream`
  and `main` atomically. Exact `--force-with-lease` expectations reject concurrent changes,
  while explicit ancestry checks prohibit history rewrites. If `main` moves while checks run,
  promotion fails and the next run must prepare a fresh candidate.

  The guard script and manifest come from the pre-merge fork `main`, so incoming code cannot
  remove its own checks. It rejects changes to `VoiceInk/OKLabs/`, `.oklabs/`, fork workflows,
  `Package.swift` and the fork's SwiftPM test directories (every `Tests/<dir>` that `Package.swift`
  names; upstream's Xcode targets `Tests/VoiceInkTests` and `Tests/VoiceInkUITests` stay upstream's),
  and checks the app hooks for Meeting mode, the ElevenLabs engine,
  vocabulary, verbatim output and the disabled upstream updater. Structural checks complement
  compiled tests; they do not prove runtime compatibility. Real Teams capture, speaker labels
  and macOS permissions still need a meeting smoke test after meaningful app changes.

  The guard also runs from a trusted pre-merge copy before the candidate push, rejecting all
  workflow additions or edits before they can run. Preparation and promotion use the existing
  `OKLABS_SYNC_TOKEN` (with the `workflow` scope); its `main` push starts a release.
  Candidate tests and app compile receive no signing or promotion secrets.
  Unchanged upstream = no-op. Rewritten upstream
  history is rejected for manual review. **A merge conflict aborts, pushes nothing and fails
  the run**. Failed contracts, tests or build leave `main` and the mirror untouched; the rejected
  candidate, if already pushed, remains available for investigation. The run summary and the `oklabs-sync` issue report failures;
  the last good release stays `latest`. Manual runs take `dry_run` (merge preview without
  pushing or running candidate validation) and a test-only `upstream_ref` (`owner/repo:ref`).

  **Auto-resolve.** A conflict is first tried by `voiceink-oklabs-autoresolve` on baldr (user
  timer 02:30, 08:30, 14:30, 20:30 UTC; GitHub-hosted runners cannot reach the LAN model proxy).
  It merges Beingpax `main` into `origin/main` in a scratch worktree, lets Claude Code
  (`~/.local/bin/oklabs-agent`, CLIProxyAPI on maestro) resolve the conflicted files and then
  review the result in a second pass, and enforces guards the agent cannot change: the final
  tree may differ from `git merge-tree --write-tree` only in the conflicted paths, no conflict
  markers, then `check-fork-contracts.py` with its manifest from the old `main`, `tests/sync.sh`
  and the fork guard unittests. It pushes one merge commit to `oklabs/auto-resolve/<upstream sha10>`
  as the GitHub App `kossoy-voiceink-autoresolve` (installed on this repo only, contents
  write; 1 h installation token per push via `GIT_ASKPASS`). That push starts
  `oklabs-test` (swift test, app compile), and `oklabs-autoresolve-pr.yml` opens the PR to `main`
  with the agent's explanation and notes it in the `oklabs-sync` issue; the agent working that
  issue checks it and merges with a merge commit. Up to 3 attempts per upstream commit, one a day, and **one pending
  PR at a time**: while any `oklabs/auto-resolve/*` branch exists, runs exit quietly. Merging
  deletes the branch (`delete_branch_on_merge`); **close the PR without merging to let the next
  attempt run** (the workflow deletes the closed PR's branch). A clean merge or an upstream
  already in `main` is a quiet exit too.

  The agent runs in `oklabs-agent`'s bubblewrap sandbox: read-only filesystem, empty `$HOME`
  (no SSH keys or Infisical identity), only the worktree and its git admin dir writable, user
  settings only (no `.claude/` settings, hooks or `.mcp.json` from the upstream-controlled
  worktree), read-only git tools plus `git add`. Every check runs from a private export of the
  old `main`'s `TRUSTED_PATHS` (`.oklabs/` and `Package.swift`, which the manifest test reads;
  `oklabs-test` runs the guard tests from the same export) with `python -I`, never from the merge worktree, so incoming top-level
  files cannot shadow modules. The `Conflicted:` trailer is written by the script as the last
  paragraph and read by the workflow from there; commit text reaches the workflow shell only
  through env variables. Repository ruleset `autoresolve-app-only-own-branches` blocks creating,
  updating and deleting every branch except `oklabs/auto-resolve/**`, with bypass for the admin
  role only, so the App cannot touch `main` or `upstream` while Oleg and `OKLABS_SYNC_TOKEN`
  (admin) keep working. The App key lives on baldr (`~/.config/voiceink-autoresolve/app.pem`,
  0600, outside the agent sandbox); canon in Infisical `services:/voiceink-autoresolve`
  (`GITHUB_APP_CLIENT_ID`, `GITHUB_APP_PRIVATE_KEY_B64`). On failure nothing is pushed; the
  script sends `repository_dispatch` `oklabs-autoresolve-failed` (same App token), and
  `oklabs-autoresolve-pr.yml` records the reason in the `oklabs-sync` issue. Run log on baldr:
  `~/.local/state/voiceink-oklabs/runs/<run>.log`. Retry an upstream commit now:
  `rm ~/.local/state/voiceink-oklabs/attempted/<sha>` on baldr, then
  `systemctl --user start voiceink-oklabs-autoresolve.service`. Preview without push or report:
  `voiceink-oklabs-autoresolve --dry-run`.

  **Agent hand-off.** Every sync problem (nightly conflict or failure, rejected candidate,
  resolver failure, resolver PR) opens or comments on the one open issue labelled
  `oklabs-sync`. A scheduled dispatcher outside GitHub starts a coding agent for that issue; the
  agent merges upstream per this section, waits for green checks, merges and closes the issue.
  A night where upstream is already in `main` closes it too. Sync problems never page a person.

  Recover a real conflict manually on a branch from current `origin/main`: fetch both remotes, merge
  `upstream/main`, resolve and validate, then open a PR. **Merge that PR with a merge commit**
  so the upstream ancestry and conflict resolution are retained; do not squash or rebase it.
  Run the sync workflow after the PR merge to fast-forward the `upstream` mirror if needed.
  For correct release provenance when the recovery PR itself includes upstream app changes,
  fast-forward the mirror to that exact upstream commit before merging the PR.

  The previous rebase workflow replayed historical fork commits on every sync. A version bump
  from 2.22 to 2.25 conflicted with an old architecture-setting insertion even after the fork's
  current tree could merge cleanly. Merging preserves prior resolutions instead of replaying
  those old patches. Run `bash .oklabs/ci/tests/sync.sh` for offline tests of repeated version
  bumps, no-op/dry-run behavior, real conflicts, rewritten upstream, prepare/promotion isolation
  and atomic race rejection. Run `python3 -m unittest discover -s .oklabs/ci/tests -p 'test_*.py' -v`
  for fork-contract regressions, including clean-but-incompatible merges and renamed fork files.
- **Update on the Mac**: Sparkle is excluded from the OKLabs updater (`UpdaterViewModel.isSparkleDisabled`, and CI strips
  `SUFeedURL`/`SUPublicEDKey`), so upstream can never replace the fork build. Updates come from
  `releases/latest` through the command below, installed automatically by the LaunchAgent in
  [Automatic update](#automatic-update).

  `VoiceInk/App/Updates/UpdaterViewModel.swift` retains the upstream implementation behind
  `#if !OKLABS`. The fork uses `VoiceInk/OKLabs/OKLabsUpdaterViewModel.swift`, an inert adapter
  with no Sparkle dependency or preference migration. This keeps upstream scheduler changes
  out of the fork instead of inserting guards throughout changing upstream methods. The adapter
  supports both the old Dashboard API and the automatic-check API introduced in upstream PR #1053.
  `OKLabsUpdaterTests` compiles these production files without linking Sparkle and verifies that
  existing automatic-check preferences and manual/scheduled actions cannot enable the updater.

## Notifications

`.oklabs/ci/notify.sh` sends Telegram messages through a bot. The token and the chat live only
in the repo secrets `TELEGRAM_BOT_TOKEN` and `TELEGRAM_CHAT_ID`; GitHub masks them in logs. A
message that cannot be delivered is a warning in the log and never fails a job.

| Event | Message |
|---|---|
| `oklabs-release` published a build | «Новая сборка VoiceInk `<version>`», one line on what changed since the previous release on another commit (upstream +N commits with their subjects, new fork commits, changed build inputs), the update command below, the release link. Sent even if the download check after publish failed, with a line saying so |
| any `oklabs-release` job failed or was cancelled | «VoiceInk release упал», the job results, the run URL |
| `oklabs-release-heal` decided on a failed run | «VoiceInk release: автопочинка …»: re-run started, no-build verify started, or why it did not act (code fix needed, unknown cause, 3 attempts used, newer push), the failed step, the deciding log line, run and heal URLs |
| `oklabs-sync` merge conflict, failure, timeout, cancel or rejected candidate | no Telegram: opens or comments on the `oklabs-sync` issue (upstream commit, files, error, run URL); an agent takes it |
| auto-resolver pushed `oklabs/auto-resolve/<sha10>` | no Telegram: the PR link in the `oklabs-sync` issue |
| auto-resolver failed | no Telegram: reason, files and resolver run id in the `oklabs-sync` issue |
| upstream is in `main` after a sync run | the `oklabs-sync` issue is closed |
| no-op night, clean sync, dry run without a conflict | nothing |

A push whose diff since the previous release touches only CI, docs, tests or the bench
(`.github/`, `*.md`, `Tests/`, `Package.swift`, `.oklabs/scribe-bench/`, `sync.sh`,
`notify.sh`) is still released but not announced. A push that touches only docs,
`oklabs-sync.yml`, `oklabs-autoresolve-pr.yml`, `sync.sh`, `notify.sh`, `.oklabs/baldr/` or `.oklabs/autoupdate/` is not released at all. Build inputs in `oklabs-release.yml`
(`DEVELOPER_DIR`, `WHISPER_TAG`, `SIGN_IDENTITY`, `TEAM_ID`) count as app changes. Manual
release runs are always announced. A re-run compares with the newest release on another
commit, never with the release its own first attempt published.

Test the channel without a build: a manual `oklabs-release` run with `telegram_test` sends one
`[TEST]` message, the new-build text for the current latest release, and builds nothing. It
is the only Telegram path that turns a run red, when the message was not delivered.

```bash
gh workflow run oklabs-release.yml -R kossoy/VoiceInk -f telegram_test=true
```

## Mac: install, update, roll back

Install/update command, created once (it verifies the checksum, the signature and Gatekeeper,
keeps the previous app as `VoiceInk.app.old`, and swaps in a staged copy with `mv`):

```bash
mkdir -p ~/.local/bin && cat > ~/.local/bin/voiceink-oklabs-update <<'SH'
#!/bin/bash
set -euo pipefail
trap 'echo "FAILED at line $LINENO: $BASH_COMMAND" >&2' ERR
T=$(mktemp -d ~/Downloads/voiceink-oklabs.XXXX); cd "$T"
echo "1/6 download"
if ! curl -fsSLO https://github.com/kossoy/VoiceInk/releases/latest/download/VoiceInk-oklabs.zip ||
   ! curl -fsSLO https://github.com/kossoy/VoiceInk/releases/latest/download/SHA256SUMS; then
    echo "GitHub browser download failed; retrying through the release asset API"
    gh release download --repo kossoy/VoiceInk --pattern VoiceInk-oklabs.zip --pattern SHA256SUMS --dir "$T" --clobber
fi
grep VoiceInk-oklabs.zip SHA256SUMS | shasum -a 256 -c -
echo "2/6 unpack"
ditto -x -k VoiceInk-oklabs.zip staged
echo "3/6 verify signature"
codesign --verify --deep --strict staged/VoiceInk.app
# No `codesign | grep -q` here: grep -q closes the pipe early, codesign gets
# SIGPIPE and pipefail aborts the script silently (seen on macOS 27.2).
SIG=$(codesign -dv staged/VoiceInk.app 2>&1)
case "$SIG" in *TeamIdentifier=LA9V2K2376*) echo "team OK";; *) echo "unexpected signature:"; echo "$SIG"; exit 1;; esac
echo "4/6 gatekeeper"
spctl -a -t exec -vv staged/VoiceInk.app
echo "5/6 install"
if pgrep -xq VoiceInk; then osascript -e 'quit app "VoiceInk"' || true; sleep 2; fi
mkdir -p ~/Applications; rm -rf ~/Applications/VoiceInk.app.old
if [ -d ~/Applications/VoiceInk.app ]; then mv ~/Applications/VoiceInk.app ~/Applications/VoiceInk.app.old; fi
mv staged/VoiceInk.app ~/Applications/VoiceInk.app
/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' ~/Applications/VoiceInk.app/Contents/Info.plist
cd ~; rm -rf "$T"
echo "6/6 launch"
[ -n "${VOICEINK_NO_OPEN:-}" ] || open ~/Applications/VoiceInk.app
SH
chmod +x ~/.local/bin/voiceink-oklabs-update
```

The download stage falls back to the GitHub CLI's official release asset API when
GitHub's browser redirect route fails. `gh` must already be installed for that
fallback; checksum, signature, team and Gatekeeper checks are unchanged. CI uses
the same fallback in `.oklabs/ci/download-release-assets.sh`, additionally binding
all downloaded assets and the checksum manifest to the expected tag, source SHA,
GitHub asset digests and the build's original checksums.

If publication succeeded but download verification failed, use the read-only
`oklabs-verify-release.yml` workflow with the exact existing `tag` and `commit`
inputs. It verifies the published release without building, signing, publishing,
installing or sending another release notification. The historical failed run
stays failed; the separate verification run records recovery.

Update (same command):

```bash
bash ~/.local/bin/voiceink-oklabs-update
```

Roll back to the previous build:

```bash
pgrep -xq VoiceInk && osascript -e 'quit app "VoiceInk"'; sleep 2; rm -rf ~/Applications/VoiceInk.app && mv ~/Applications/VoiceInk.app.old ~/Applications/VoiceInk.app && open ~/Applications/VoiceInk.app
```

After a manual rollback, hold automatic updates (`rm` the file to resume):

```bash
mkdir -p ~/Library/Application\ Support/voiceink-autoupdate && touch ~/Library/Application\ Support/voiceink-autoupdate/hold
```

Switch back to the upstream streaming engine without reinstalling (and forward again with `oklabs`):

```bash
defaults write com.prakashjoshipax.VoiceInk oklabs.scribeEngine -string upstream
```

The first install over an ad-hoc `make local` build needs one permission reset, because the
grants belong to the old signature; Developer ID builds keep them across updates:

```bash
for s in Microphone Accessibility ScreenCapture AppleEvents PostEvent ListenEvent; do tccutil reset $s com.prakashjoshipax.VoiceInk; done
```

### Automatic update

`.oklabs/autoupdate/` holds a per-user LaunchAgent (`uk.oklabs.voiceink-autoupdate`, no sudo)
that runs the command above when a newer release is published. Install or reinstall it from a
checkout; `--uninstall` removes it:

```bash
bash .oklabs/autoupdate/install.sh
```

It installs `~/.local/bin/voiceink-autoupdate`, compiles the `voiceink-state` probe into
`~/.local/libexec/voiceink-autoupdate/` and loads `~/Library/LaunchAgents/uk.oklabs.voiceink-autoupdate.plist`
(at login and every 15 minutes, which also covers wake). Each run:

1. Reads the latest tag from the `releases/latest` redirect and release commits from
   `git ls-remote` (no REST API, so the shared unauthenticated rate limit does not matter).
   It updates only when the installed app's source commit (version suffix `+oklabs.<UTC>.<sha7>`,
   or `OKLabsSourceRevision` from `build-local.sh`) is the commit of an older
   published release; a local build of an unpublished commit is left alone.
2. If VoiceInk is running, it defers to the next run unless VoiceInk's own microphone input is
   off (CoreAudio `kAudioProcessPropertyIsRunningInput` for the VoiceInk process; dictation and
   Meeting mode both capture the microphone), VoiceInk is not frontmost, the user has been idle
   for at least 3 minutes (`HIDIdleTime`) and VoiceInk uses under 15% CPU (no local transcription).
3. Moves an existing `VoiceInk.app.old` to `VoiceInk.app.old.before-<timestamp>` (the two newest
   are kept), quits VoiceInk through `NSRunningApplication.terminate`, runs
   `voiceink-oklabs-update` with `VOICEINK_NO_OPEN=1`, checks the new revision, signature and
   team, relaunches VoiceInk in the background if it was running and posts a notification with
   the old and new release. A failure keeps or restores the previous app, notifies once per
   release and is retried at most three times.

`voiceink-autoupdate --check` prints the decision without installing. Log:
`~/Library/Logs/voiceink-autoupdate.log`; state: `~/Library/Application Support/voiceink-autoupdate/`.
Disable without uninstalling (persists across logins; `install.sh` re-enables):

```bash
launchctl bootout gui/$(id -u)/uk.oklabs.voiceink-autoupdate; launchctl disable gui/$(id -u)/uk.oklabs.voiceink-autoupdate
```

## Settings: `oklabs.*` defaults keys

`defaults write com.prakashjoshipax.VoiceInk <key> <value>`; restart the app afterwards.

| Key | Type, default | Meaning |
|---|---|---|
| `oklabs.scribeEngine` | string, `oklabs` | `upstream` = LLMkit's ElevenLabs client instead of the fork engine |
| `oklabs.keytermsFile` | string, unset | one-time import into Vocabulary on launch: one term per line (`#` comments) or a JSON string array |
| `oklabs.managedMode` | bool, `false` | on every launch (after onboarding), make the "Scribe" mode default: the `oklabs.scribeModel` Scribe model with realtime on, language auto, no AI, no screen/selection/clipboard context; disable every other mode |
| `oklabs.stripBracketedText` | bool, `false` | upstream's removal of `()`, `[]`, `{}` and `<tag>…</tag>` from transcripts |
| `oklabs.applyWordReplacements` | bool, `false` | apply Dictionary → Word Replacements |
| `oklabs.prePasteDelayMs` | int, `200` | delay before paste, clamped to 0-500 ms |
| `oklabs.notifyOnFailure` | bool, `true` | notification with Retry (re-transcribes, copies to the clipboard) when a transcription fails |
| `oklabs.scribeModel` | string, `scribe_v3` | model the managed "Scribe" mode is reset to on every launch: `scribe_v3`, `scribe_v2` or `scribe_v2_medical`; anything else means `scribe_v3`. The one switch back to V2 |
| `oklabs.scribeRealtimeModel` | string, unset | force the fork engine's live model, e.g. `scribe_v2_realtime`; unset = follow the mode's Scribe model (V3 → `scribe_v3_live`, V2 and V2 Medical → `scribe_v2_realtime`) |
| `oklabs.scribeNoVerbatim` | bool, `false` | send `no_verbatim=true` to OKLabs live dictation and its batch fallback: Scribe removes filler words, false starts and disfluencies, and in practice spoken profanity with them; `false` keeps the transcript verbatim |
| `oklabs.scribeEndpoint` | string, unset | realtime endpoint override, e.g. a regional `wss://…/v1/speech-to-text/realtime` |

The fork also registers these upstream keys as `false` by default:
`IsAutomaticVocabularyCorrectionEnabled`, `IsAutoLearnDictionaryEnabled`,
`VoiceInkChecksForUpdatesOnLaunch`, `enableAnnouncements`. The ElevenLabs key lives in the login
Keychain (service `com.prakashjoshipax.VoiceInk.Local`, account `elevenLabsAPIKey`); a Data value
written to `LocalKeychain_elevenLabsAPIKey` is moved there on first use. The build ships no
keyterms.

Manage ElevenLabs keyterms in **Dictionary → Vocabulary**. With ElevenLabs selected, the editor
shows the request budget for this list and checks new entries before saving. Realtime requests from
the OKLabs engine accept at most 100 terms and 1,000 total characters. Batch requests use their own
limits of 1,000 terms, 50 characters and five words per term.

On launch the app imports a configured legacy `oklabs.keytermsFile` into the existing Vocabulary,
skipping duplicate spellings. The source file is kept for rollback, and later file edits do not
change Vocabulary or restore deleted terms. Live and batch ElevenLabs requests use the saved
Vocabulary list as their only source of keyterms.

Upstream removed the vocabulary-correction toggle in November 2026. The fork keeps
`IsAutomaticVocabularyCorrectionEnabled` as an explicit opt-in: unset or `false`
preserves verbatim text; `true` enables the upstream phonetic matcher. This applies
to live dictation, file transcription and history retranscription.

## Scribe engine behaviour

Model: the live model follows the mode's Scribe model, so the Scribe V2 / V3 choice in the UI
is honoured (V3 → `scribe_v3_live`, V2 and V2 Medical → `scribe_v2_realtime`; ElevenLabs has no
live medical model). With `oklabs.managedMode` on, that choice is reset on every launch to
`oklabs.scribeModel` (default `scribe_v3`); change the key, not the UI, to stay on V2. Both
live models take the same parameters (manual commit, `no_verbatim`, up to 100 keyterms
and 1,000 characters total), see https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime.
Meetings default to Scribe V3 batch when dictation runs on Scribe V2; a model picked in the meeting window wins.

100 ms frames; the client commits at the first 0.3 s pause after 30 s and always by 34 s, so the
server's ~36 s auto-commit never fires; every commit is counted and answered (`commit_throttled`
counts as an answer, unsolicited server commits are kept), and all segments are joined; the final
segment is padded to 0.35 s; a socket write blocked for 2 s marks the stream failed; after stop
the wait is at most 8 s, counted from the stop request. A failed stream re-uploads the whole
recording to the mode's batch model (`scribe_v3` by default); a bad key, quota or terms error is reported without a retry.

## Real-voice harness

`scribe-bench` (release asset) streams local recordings (default: Raycast's
`~/Library/Application Support/com.raycast.macos/dictation-recordings`) through the same
`ScribeLiveSession` and prints only aggregate numbers: WER and Latin-term retention scored like
the dictation benchmark, failures, stop-to-text latency at upload speed and at 1x, and an A/B of
VoiceInk's capture resampler against AVAudioConverter on recordings made at ≥ 32 kHz. Nothing
else is printed or written. `scribe-bench --help` lists the options; it needs
`ELEVENLABS_API_KEY` in the environment.
