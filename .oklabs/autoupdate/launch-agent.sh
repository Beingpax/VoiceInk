#!/bin/bash
# Shared by the updater, installer and the app's watchdog (macOS Bash 3.2).
AGENT_LABEL=uk.oklabs.voiceink-autoupdate
AGENT_DOMAIN="gui/$(id -u)"
AGENT_SERVICE="$AGENT_DOMAIN/$AGENT_LABEL"
AGENT_PLIST="$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"
STATE_DIR="${VOICEINK_AUTOUPDATE_STATE:-$HOME/Library/Application Support/voiceink-autoupdate}"
LOG="${VOICEINK_AUTOUPDATE_LOG:-$HOME/Library/Logs/voiceink-autoupdate.log}"
HOLD_SECONDS=86400

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >>"$LOG"; }

# Hold status is shared so the watchdog and the updater agree at the deadline.
# A blank or malformed file uses mtime + 24 hours. Missing means no hold.
hold_status() {
    local contents expiry mtime
    [ -f "$STATE_DIR/hold" ] || { echo absent; return; }
    contents=$(cat "$STATE_DIR/hold") || contents=
    if [[ "$contents" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] &&
        expiry=$(/bin/date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$contents" +%s 2>/dev/null); then
        :
    else
        mtime=$(/usr/bin/stat -f %m "$STATE_DIR/hold" 2>/dev/null) || { echo absent; return; }
        expiry=$((mtime + HOLD_SECONDS))
    fi
    if [ "$(/bin/date +%s)" -lt "$expiry" ]; then echo active; else echo expired; fi
}

agent_loaded() { launchctl print "$AGENT_SERVICE" >/dev/null 2>&1; }
agent_disabled() {
    launchctl print-disabled "$AGENT_DOMAIN" 2>/dev/null |
        grep -E "^[[:space:]]*\"$AGENT_LABEL\"[[:space:]]*=>[[:space:]]*(disabled|true)[[:space:]]*$" >/dev/null
}

ensure_agent() {
    [ -f "$AGENT_PLIST" ] || return 0
    launchctl enable "$AGENT_SERVICE" || return 1
    if ! agent_loaded; then
        # The app and a manual installer may race to bootstrap the same job.
        launchctl bootstrap "$AGENT_DOMAIN" "$AGENT_PLIST" || agent_loaded
    fi
}

watchdog_needs_repair() {
    [ -f "$AGENT_PLIST" ] && [ "$(hold_status)" != active ] &&
        { ! agent_loaded || agent_disabled; }
}

# Atomic replacement lets a running Bash process finish reading its old script.
install_script() (
    set -e
    local staged
    staged=$(mktemp "$2.XXXXXX") || exit 1
    trap 'rm -f "$staged"' EXIT
    install -m 0755 "$1" "$staged" && mv -f "$staged" "$2"
)

if [ "${1:-}" = "--watchdog" ] && [ "${BASH_SOURCE[0]}" = "$0" ]; then
    [ -f "$AGENT_PLIST" ] || exit 0
    mkdir -p "$STATE_DIR" "$(dirname "$LOG")" "$HOME/.local/bin" || exit 1
    run=${2:-}
    previous=$(cat "$STATE_DIR/script-release-run" 2>/dev/null) || previous=0
    # A rollback or local build must not downgrade the installed scripts.
    if [[ "$run" =~ ^[0-9]+$ ]] && [ "$run" -gt "$previous" ]; then
        here=$(cd "$(dirname "$0")" && pwd) || exit 1
        if install_script "$here/launch-agent.sh" "$HOME/.local/bin/voiceink-launch-agent.sh" &&
            install_script "$here/voiceink-oklabs-update" "$HOME/.local/bin/voiceink-oklabs-update" &&
            install_script "$here/voiceink-autoupdate" "$HOME/.local/bin/voiceink-autoupdate"; then
            printf '%s\n' "$run" >"$STATE_DIR/script-release-run"
            log "watchdog installed updater scripts from release run $run"
        else
            log "watchdog failed to install updater scripts"
        fi
    fi
    if watchdog_needs_repair; then
        if ensure_agent >>"$LOG" 2>&1; then
            log "watchdog restored $AGENT_LABEL"
        else
            log "watchdog failed to restore $AGENT_LABEL"
            exit 1
        fi
    fi
fi
