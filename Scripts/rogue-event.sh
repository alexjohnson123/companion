#!/bin/bash
# Reports agent activity to the Companion session spool.
#
#   rogue-event.sh <working|waiting|idle|end> [agent]
#
# The hook's JSON payload is read from stdin and a per-session state file is
# written (or removed on "end"). `agent` names the tool for Bubble labels and
# defaults to Claude.
#
# Claude Code and Codex emit the same hook payload shape (session_id, cwd,
# transcript_path, tool_name, last_assistant_message), so one script serves
# both. Installed copy lives at ~/.companion/rogue-event.sh; this file
# in the repo is the source of truth — install it with Scripts/install.sh.
# Always exits 0 — a Companion problem must never block the agent.
#
# JSON is read and written with /usr/bin/plutil, which ships with macOS itself.
# The obvious tools do not: on a Mac with no Xcode Command Line Tools installed
# /usr/bin/python3 is a stub that raises a GUI installer prompt instead of
# running, and this hook fires on every turn. Everything used here is base
# macOS, so the app works for people who never install Xcode.

STATE="${1:-idle}"
AGENT="${2:-Claude}"
SPOOL="$HOME/.companion/sessions"
mkdir -p "$SPOOL" 2>/dev/null

PAYLOAD="$(mktemp -t companion-payload)" || exit 0
RECORD="$PAYLOAD.plist"
trap 'rm -f "$PAYLOAD" "$RECORD"' EXIT
cat > "$PAYLOAD" 2>/dev/null

# A string field from the payload, or empty if absent. `raw` is the only
# extraction format plutil emits for a bare string — `json` rejects one as an
# invalid top-level object.
field() {
    /usr/bin/plutil -extract "$1" raw -o - -- "$PAYLOAD" 2>/dev/null
}

SESSION_ID="$(field session_id)"
# The id names a file and arrives from outside, so keep it to characters that
# can only ever produce a leaf name inside the spool.
SESSION_ID="${SESSION_ID//[^A-Za-z0-9._-]/}"
# Without an id there's no telling sessions apart, and a shared fallback name
# would have them overwrite one another, so report nothing.
[ -n "$SESSION_ID" ] || exit 0
FILE="$SPOOL/$SESSION_ID.json"

if [ "$STATE" = "end" ]; then
    rm -f "$FILE" 2>/dev/null
    exit 0
fi

CWD="$(field cwd)"
[ -n "$CWD" ] || CWD="$PWD"
LABEL="$(basename "$CWD" 2>/dev/null)"
[ -n "$LABEL" ] || LABEL="session"

# Assembled as a plist so plutil owns the escaping: session labels and closing
# messages carry quotes and newlines that a printf'd JSON document would
# corrupt, and an unreadable session file is one the Pet silently never shows.
printf '%s' '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict/></plist>' > "$RECORD"

put() {
    [ -n "$2" ] || return 0
    /usr/bin/plutil -insert "$1" -string "$2" -- "$RECORD" 2>/dev/null
}

put state "$STATE"
put label "$LABEL"
put agent "${AGENT:-Claude}"
/usr/bin/plutil -insert timestamp -integer "$(date +%s)" -- "$RECORD" 2>/dev/null

# Optional context the app uses to say what the session is *doing*. Codex
# supplies last_assistant_message on Stop; Claude's transcript carries the
# equivalent, so the app falls back to reading it.
put transcriptPath "$(field transcript_path)"
put message "$(field message)"
put toolName "$(field tool_name)"
put summary "$(field last_assistant_message)"
put workspace "${CMUX_WORKSPACE_ID:-}"

# The agent's own process, so the app can drop a session whose terminal was
# closed without a SessionEnd: the nearest ancestor that isn't a shell. The
# agent runs this hook through a shell, so $PPID alone is usually that shell.
agent_pid() {
    local pid="$PPID" comm
    for _ in 1 2 3 4 5; do
        [ -n "$pid" ] && [ "$pid" -gt 1 ] 2>/dev/null || return 1
        comm="$(/bin/ps -o comm= -p "$pid" 2>/dev/null)" || return 1
        case "${comm##*/}" in
            sh|bash|zsh|dash|-sh|-bash|-zsh) pid="$(/bin/ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')" ;;
            *) echo "$pid"; return 0 ;;
        esac
    done
    return 1
}
if PID="$(agent_pid)"; then
    /usr/bin/plutil -insert pid -integer "$PID" -- "$RECORD" 2>/dev/null
fi

# Land the file in one step. The app watches this directory and decodes whole
# files, so it must never observe a half-written one — hence staging the temp
# copy inside the spool, on the same filesystem, where mv is a rename. Each
# write stages under its own name, so two hooks for one session can't write
# into the same temp file. The name has no .json extension, so the app
# ignores it while it is being written.
STAGED="$(mktemp "$SPOOL/.$SESSION_ID.XXXXXX" 2>/dev/null)" || exit 0
if /usr/bin/plutil -convert json -o "$STAGED" -- "$RECORD" 2>/dev/null; then
    mv -f "$STAGED" "$FILE" 2>/dev/null
else
    rm -f "$STAGED" 2>/dev/null
fi

exit 0
