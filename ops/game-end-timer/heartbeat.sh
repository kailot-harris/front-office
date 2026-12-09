#!/usr/bin/env bash
# Desktop timer tick for the Game-end watch (front-office#349).
#
# Run by fo-game-end-timer.service every 15 minutes, 17:00-11:59 UTC
# (fo-game-end-timer.timer). Each tick:
#   1. dispatches game-end-watch.yml on kailot-harris/front-office;
#   2. checks that a Game-end watch run of any event type has succeeded in the
#      last 2 hours;
#   3. posts to the desktop-only Discord webhook when either check fails, at
#      most once per failure kind per 2 hours, and once "recovered" when a tick
#      is clean again.
# Outside the window it does nothing and sends nothing.
#
# Reads ~/.config/fo-game-end-timer/env (mode 600, outside git):
#   GH_TOKEN             fine-grained PAT: kailot-harris/front-office only,
#                        Actions read and write, nothing else. Not SUBTREE_TOKEN.
#   DISCORD_WEBHOOK_URL  webhook used only by the desktop.
# Alert text holds only the time, the failure kind and a link. It never
# includes the token or gh's error output (that goes to journald only).
#
# Usage: heartbeat.sh             one tick
#        heartbeat.sh --test-alert   post one test message and exit
#
# Overrides, for tests only: FO_TIMER_ENV_FILE, FO_TIMER_STATE_DIR,
# FO_TIMER_NOW (epoch seconds), FO_TIMER_ALLOW_ANY_MODE=1.

set -u

REPO="kailot-harris/front-office"
WORKFLOW="game-end-watch.yml"
WORKFLOW_URL="https://github.com/$REPO/actions/workflows/$WORKFLOW"
STALE_SECONDS=7200        # no successful run for this long -> alert
REALERT_SECONDS=7200      # at most one alert per kind in this period

ENV_FILE="${FO_TIMER_ENV_FILE:-$HOME/.config/fo-game-end-timer/env}"
STATE_DIR="${FO_TIMER_STATE_DIR:-$HOME/.local/state/fo-game-end-timer}"
NOW="${FO_TIMER_NOW:-$(date -u +%s)}"

log() { printf '%s\n' "$*"; }   # stdout goes to journald

# --- configuration -----------------------------------------------------------

if [ ! -r "$ENV_FILE" ]; then
  log "error: $ENV_FILE is missing or unreadable; nothing dispatched"
  exit 2
fi
if [ "${FO_TIMER_ALLOW_ANY_MODE:-0}" != "1" ]; then
  mode="$(stat -c %a "$ENV_FILE" 2>/dev/null || echo unknown)"
  case "$mode" in
    600|400) ;;
    *) log "error: $ENV_FILE has mode $mode; run: chmod 600 $ENV_FILE"; exit 2 ;;
  esac
fi
GH_TOKEN=""
DISCORD_WEBHOOK_URL=""
# shellcheck disable=SC1090
. "$ENV_FILE"
export GH_TOKEN
# Never let gh fall back to another stored login: this token is the only one.
unset GITHUB_TOKEN GH_ENTERPRISE_TOKEN
export GH_PROMPT_DISABLED=1 GH_NO_UPDATE_NOTIFIER=1

mkdir -p "$STATE_DIR"
chmod 700 "$STATE_DIR" 2>/dev/null || true

# --- helpers -----------------------------------------------------------------

stamp() { date -u -d "@$NOW" '+%Y-%m-%d %H:%M UTC'; }

in_window() {
  local hour
  hour=$((10#$(date -u -d "@$NOW" +%H)))
  [ "$hour" -ge 17 ] || [ "$hour" -le 11 ]
}

post_discord() { # post_discord "message"; returns non-zero if the post failed
  local msg="$1" body
  if [ -z "$DISCORD_WEBHOOK_URL" ]; then
    log "warn: DISCORD_WEBHOOK_URL is not set; alert not sent: $msg"
    return 1
  fi
  # The message is built here from fixed text, a timestamp and a GitHub URL,
  # so it holds no quotes or backslashes; escape them anyway.
  msg="${msg//\\/\\\\}"
  msg="${msg//\"/\\\"}"
  body="{\"content\":\"$msg\"}"
  if curl -fsS -m 20 -o /dev/null -H 'Content-Type: application/json' \
      -d "$body" "$DISCORD_WEBHOOK_URL"; then
    return 0
  fi
  log "warn: Discord post failed; will retry next tick"
  return 1
}

# A kind is "active" while its file exists; the file holds the time of the
# last alert sent for it.
alert() { # alert kind link
  local kind="$1" link="$2" file="$STATE_DIR/active-$1" last=0
  [ -f "$file" ] && last="$(cat "$file" 2>/dev/null || echo 0)"
  if [ $((NOW - last)) -lt "$REALERT_SECONDS" ]; then
    log "alert $kind already sent at $(date -u -d "@$last" '+%H:%M UTC'); not repeating"
    return 0
  fi
  if post_discord "Game-end timer (desktop) $(stamp): $kind. $link"; then
    printf '%s\n' "$NOW" > "$file"
    log "alert sent: $kind"
  elif [ ! -f "$file" ]; then
    # Keep the kind active even if Discord is down, so a later clean tick
    # still sends "recovered"; 0 makes the next tick try the alert again.
    printf '0\n' > "$file"
  fi
}

recover_if_active() {
  local f kinds=""
  for f in "$STATE_DIR"/active-*; do
    [ -f "$f" ] || continue
    kinds="$kinds ${f##*/active-}"
  done
  [ -n "$kinds" ] || return 0
  if post_discord "Game-end timer (desktop) $(stamp): recovered from${kinds}. $WORKFLOW_URL"; then
    rm -f "$STATE_DIR"/active-*
    log "recovered:$kinds"
  fi
}

classify_dispatch_error() { # reads gh stderr on stdin, prints a kind
  local err
  err="$(cat)"
  case "$err" in
    *"gh auth login"*|*"not logged in"*|*"GH_TOKEN"*) echo "gh-logged-out" ;;
    *"HTTP 401"*|*"Bad credentials"*) echo "dispatch-auth" ;;
    *"disabled"*) echo "dispatch-workflow-disabled" ;;
    *"HTTP 403"*|*"Resource not accessible"*) echo "dispatch-forbidden" ;;
    *"HTTP 404"*) echo "dispatch-not-found" ;;
    *"could not resolve"*|*"dial tcp"*|*"connection"*|*"timeout"*|*"TLS"*|*"no such host"*)
      echo "dispatch-network" ;;
    *) echo "dispatch-failed" ;;
  esac
}

# --- main --------------------------------------------------------------------

if [ "${1:-}" = "--test-alert" ]; then
  post_discord "Game-end timer (desktop) $(stamp): test alert, no action needed. $WORKFLOW_URL" \
    && log "test alert sent" && exit 0
  exit 1
fi

if ! in_window; then
  log "outside 17:00-11:59 UTC; nothing to do"
  exit 0
fi

status=0
clean=1

if [ -z "$GH_TOKEN" ]; then
  log "error: GH_TOKEN is empty in $ENV_FILE"
  alert "gh-logged-out" "$WORKFLOW_URL"
  exit 1
fi

if err="$(gh workflow run "$WORKFLOW" -R "$REPO" 2>&1 >/dev/null)"; then
  log "dispatched $WORKFLOW"
else
  kind="$(printf '%s' "$err" | classify_dispatch_error)"
  log "dispatch failed ($kind): $err"
  alert "$kind" "$WORKFLOW_URL"
  clean=0
  status=1
fi

if [ "$clean" = 1 ]; then
  # Any event type counts: the GitHub */15 schedule is the backup trigger.
  if last="$(gh run list -R "$REPO" --workflow "$WORKFLOW" --status success -L 1 \
      --json updatedAt,url -q '.[0] | "\(.updatedAt) \(.url)"' 2>&1)"; then
    if [ -z "$last" ]; then
      log "no successful $WORKFLOW run found"
      alert "no-successful-run-2h" "$WORKFLOW_URL"
      clean=0
    else
      at="${last%% *}"
      url="${last#* }"
      age=$((NOW - $(date -u -d "$at" +%s)))
      if [ "$age" -gt "$STALE_SECONDS" ]; then
        log "last successful run is ${age}s old: $url"
        alert "no-successful-run-2h" "$url"
        clean=0
      else
        log "last successful run ${age}s ago: $url"
      fi
    fi
  else
    kind="$(printf '%s' "$last" | classify_dispatch_error)"
    kind="${kind/dispatch/run-list}"
    log "run list failed ($kind): $last"
    alert "$kind" "$WORKFLOW_URL"
    clean=0
    status=1
  fi
fi

if [ "$clean" = 1 ]; then
  recover_if_active
fi

exit "$status"
