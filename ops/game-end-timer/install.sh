#!/usr/bin/env bash
# Installs the Game-end watch timer (front-office#349) on the CI runner host.
# Copies the script and units into place and reloads systemd. It does NOT
# enable or start the timer; see docs/ci-runner-host.md, "Game-end watch timer".
#
# Usage: sudo ops/game-end-timer/install.sh <ci-user>
set -eu

if [ "$(id -u)" != 0 ]; then
  echo "run with sudo" >&2; exit 1
fi
CI_USER="${1:?usage: sudo $0 <ci-user>}"
id "$CI_USER" >/dev/null

HERE="$(cd "$(dirname "$0")" && pwd)"
install -d -m 755 /usr/local/lib/fo-game-end-timer
install -m 755 "$HERE/heartbeat.sh" /usr/local/lib/fo-game-end-timer/heartbeat.sh
sed "s/__CI_USER__/$CI_USER/" "$HERE/fo-game-end-timer.service" \
  > /etc/systemd/system/fo-game-end-timer.service
install -m 644 "$HERE/fo-game-end-timer.timer" /etc/systemd/system/fo-game-end-timer.timer
systemctl daemon-reload
systemd-analyze verify /etc/systemd/system/fo-game-end-timer.timer \
  /etc/systemd/system/fo-game-end-timer.service
echo "Installed. Not enabled. Next ticks would be:"
systemd-analyze calendar --iterations=4 '*-*-* 00..11,17..23:00/15:00 UTC'
