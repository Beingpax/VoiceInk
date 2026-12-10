#!/bin/bash
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export HOME="$T"
source "$HERE/launch-agent.sh"
mkdir -p "$STATE_DIR" "$(dirname "$AGENT_PLIST")"
loaded=0
disabled=0
calls=
launchctl() {
    case "$1" in
        print) [ "$loaded" = 1 ] ;;
        print-disabled)
            if [ "$disabled" = 1 ]; then
                echo "    \"$AGENT_LABEL\" => disabled"
            fi
            ;;
        enable) calls+=enable; disabled=0 ;;
        bootstrap) calls+=",bootstrap"; loaded=1 ;;
        *) exit 2 ;;
    esac
}
expect_repair() {
    local actual=no
    if watchdog_needs_repair; then actual=yes; fi
    if [ "$actual" != "$1" ]; then
        echo "expected repair=$1, got $actual ($2)" >&2
        exit 1
    fi
}
expect_repair no "no plist"
touch "$AGENT_PLIST"
expect_repair yes "missing service"
ensure_agent
[ "$calls" = "enable,bootstrap" ]
expect_repair no "loaded service"
disabled=1
expect_repair yes "loaded but disabled"
calls=
ensure_agent
[ "$calls" = "enable" ]
loaded=0
touch "$STATE_DIR/hold"
[ "$(hold_status)" = active ]
expect_repair no "fresh blank hold"
touch -t 200001010000 "$STATE_DIR/hold"
[ "$(hold_status)" = expired ]
expect_repair yes "stale blank hold"
printf '%s\n' '2000-01-01T00:00:00Z' >"$STATE_DIR/hold"
[ "$(hold_status)" = expired ]
expect_repair yes "explicit expiry overrides recent mtime"
printf '%s\n' '2099-01-01T00:00:00Z' >"$STATE_DIR/hold"
[ "$(hold_status)" = active ]
expect_repair no "future expiry"
printf '%s\n' 'invalid deadline' >"$STATE_DIR/hold"
touch -t 200001010000 "$STATE_DIR/hold"
expect_repair yes "stale malformed hold"
echo "LaunchAgent recovery and hold tests passed"
