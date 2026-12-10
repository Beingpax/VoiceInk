#!/bin/bash
# Install the VoiceInk updater and per-user LaunchAgent. Requires Swift (Xcode or CLT).
# To pause updates, use the expiring hold file documented in .oklabs/README.md.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
source "$HERE/launch-agent.sh"
LIBEXEC="$HOME/.local/libexec/voiceink-autoupdate"
BIN="$HOME/.local/bin"

if [ "${1:-}" = "--uninstall" ]; then
    rm -f "$AGENT_PLIST"
    if agent_loaded; then launchctl bootout "$AGENT_SERVICE"; fi
    rm -f "$BIN/voiceink-autoupdate"
    rm -rf "$LIBEXEC"
    echo "removed $AGENT_LABEL"
    exit 0
fi

mkdir -p "$LIBEXEC" "$BIN" "$(dirname "$AGENT_PLIST")" "$(dirname "$LOG")"
T=$(mktemp -d)
cleanup() {
    status=$?
    rm -rf "$T"
    # A preparation failure must not strand an already installed agent.
    if [ "$status" -ne 0 ] && [ -f "$AGENT_PLIST" ]; then
        ensure_agent || echo "could not restore $AGENT_LABEL" >&2
    fi
    exit "$status"
}
trap cleanup EXIT

xcrun swiftc -O -o "$T/voiceink-state" "$HERE/voiceink-state.swift"
"$T/voiceink-state" state
sed "s|@HOME@|$HOME|g" "$HERE/$AGENT_LABEL.plist.in" >"$T/agent.plist"
plutil -lint -s "$T/agent.plist"
install_script "$T/voiceink-state" "$LIBEXEC/voiceink-state"
install_script "$HERE/launch-agent.sh" "$BIN/voiceink-launch-agent.sh"
install_script "$HERE/voiceink-oklabs-update" "$BIN/voiceink-oklabs-update"
install_script "$HERE/voiceink-autoupdate" "$BIN/voiceink-autoupdate"
# No bootout is needed. A loaded job will use the new scripts on its next run.
plist_stage=$(mktemp "$AGENT_PLIST.XXXXXX")
if ! install -m 0644 "$T/agent.plist" "$plist_stage" || ! mv -f "$plist_stage" "$AGENT_PLIST"; then
    rm -f "$plist_stage"
    exit 1
fi
ensure_agent
echo "loaded $AGENT_LABEL; log: ~/Library/Logs/voiceink-autoupdate.log"
