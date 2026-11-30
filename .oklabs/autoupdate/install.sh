#!/bin/bash
# Installs (or with --uninstall removes) the VoiceInk auto-update LaunchAgent
# for the current user. No sudo. Needs ~/.local/bin/voiceink-oklabs-update
# (README: "Mac: install, update, roll back") and swiftc (Xcode or CLT).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
LABEL=uk.oklabs.voiceink-autoupdate
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LIBEXEC="$HOME/.local/libexec/voiceink-autoupdate"
DOMAIN="gui/$(id -u)"

launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
if [ "${1:-}" = "--uninstall" ]; then
    rm -f "$PLIST" "$HOME/.local/bin/voiceink-autoupdate"
    rm -rf "$LIBEXEC"
    echo "removed $LABEL"
    exit 0
fi

[ -x "$HOME/.local/bin/voiceink-oklabs-update" ] || [ -f "$HOME/.local/bin/voiceink-oklabs-update" ] ||
    { echo "missing ~/.local/bin/voiceink-oklabs-update (see .oklabs/README.md)" >&2; exit 1; }

mkdir -p "$LIBEXEC" "$HOME/.local/bin" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
xcrun swiftc -O -o "$LIBEXEC/voiceink-state.new" "$HERE/voiceink-state.swift"
mv "$LIBEXEC/voiceink-state.new" "$LIBEXEC/voiceink-state"
install -m 0755 "$HERE/voiceink-autoupdate" "$HOME/.local/bin/voiceink-autoupdate"
sed "s|@HOME@|$HOME|g" "$HERE/$LABEL.plist.in" >"$PLIST"
plutil -lint -s "$PLIST"
"$LIBEXEC/voiceink-state" state
launchctl enable "$DOMAIN/$LABEL"
launchctl bootstrap "$DOMAIN" "$PLIST"
echo "loaded $LABEL; log: ~/Library/Logs/voiceink-autoupdate.log"
