#!/bin/sh
set -eu

export STATE_DIR="${STATE_DIR:-/state}"
mkdir -p "$STATE_DIR"

HEALTH_JSON="$STATE_DIR/health.json"
HEALTH_TXT="$STATE_DIR/healthz"

write_ok() {
  echo "OK" > "$HEALTH_TXT"
}

write_err() {
  echo "ERROR" > "$HEALTH_TXT"
}

# Locks eines hart beendeten Containers entfernen, sonst wird jeder Lauf übersprungen
rmdir "$STATE_DIR"/lock_* 2>/dev/null || true

# initial
echo '{"status":"starting","message":"container_started"}' > "$HEALTH_JSON"
write_ok

# Mini Webserver
python3 -u -m http.server 22222 --directory "$STATE_DIR" --bind 0.0.0.0 &
WEBPID="$!"
SLEEPPID=""

cleanup() {
  kill "$WEBPID" ${SLEEPPID:+"$SLEEPPID"} 2>/dev/null || true
}
trap cleanup EXIT
trap 'exit 0' INT TERM

while true; do
  if /app/hetzner-ddns.sh; then
    write_ok
  else
    write_err
  fi
  # im Hintergrund + wait, damit "docker stop" sofort greift
  sleep 300 &
  SLEEPPID="$!"
  wait "$SLEEPPID"
done
