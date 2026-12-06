#!/usr/bin/env bash
#
# smoke.sh — drives one ride through the running server over HTTP.
#
# The unit tests prove the state machine is right. This proves the state machine
# is actually wired to the routes, the JSON encodes the way the app expects, and
# an illegal transition comes back as 409 rather than a 500 or a silent success.
#
# Runs identically on your Mac and on CI, which is the point: when CI fails you
# reproduce it with one command instead of reading a log.
#
#   ./Scripts/smoke.sh                 # builds if needed, starts, checks, stops
#   PORT=9100 ./Scripts/smoke.sh       # if 8099 is taken
#
set -euo pipefail

PORT="${PORT:-8099}"
BASE="http://127.0.0.1:${PORT}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BINARY="$ROOT/.build/debug/TaxiServer"
SERVER_PID=""

pass() { printf '  ok   %s\n' "$1"; }
fail() { printf '  FAIL %s\n' "$1" >&2; exit 1; }

cleanup() {
  if [ -n "$SERVER_PID" ] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

# ---------------------------------------------------------------- start it up

[ -x "$BINARY" ] || { echo "building…"; (cd "$ROOT" && swift build); }

echo "starting TaxiServer on :${PORT}"
PORT="$PORT" "$BINARY" > /tmp/taxiserver-smoke.log 2>&1 &
SERVER_PID=$!

for _ in $(seq 1 60); do
  if curl -fsS "$BASE/health" >/dev/null 2>&1; then break; fi
  if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    echo "server exited before it was ready:" >&2
    cat /tmp/taxiserver-smoke.log >&2
    exit 1
  fi
  sleep 1
done
curl -fsS "$BASE/health" >/dev/null || fail "server never became healthy"

echo
echo "checks"

# ------------------------------------------------------------------- health

[ "$(curl -fsS "$BASE/health" | jq -r .status)" = "ok" ] || fail "health is not ok"
pass "health reports ok"

# -------------------------------------------------------------- availability

AVAIL=$(curl -fsS "$BASE/v1/drivers/nearby?lat=37.3297&lon=-121.9024&class=single")
[ "$(jq -r .free <<<"$AVAIL")" -ge 1 ] || fail "no single free at Diridon"
[ "$(jq -r .free <<<"$AVAIL")" -le "$(jq -r .nearby <<<"$AVAIL")" ] || fail "free exceeds nearby"
pass "availability: $(jq -r .free <<<"$AVAIL") of $(jq -r .nearby <<<"$AVAIL") singles free"

# ------------------------------------------------------- create and dispatch

RIDE=$(curl -fsS -X POST "$BASE/v1/rides" -H 'content-type: application/json' -d '{
  "pickup":{"latitude":37.3297,"longitude":-121.9024},
  "dropoff":{"latitude":37.3639,"longitude":-121.9289},
  "pickupName":"San Jose Diridon Station","dropoffName":"SJC Airport",
  "vehicleClass":"single","riders":2,"fareCents":1370}')

ID=$(jq -r .ride.id <<<"$RIDE")
[ "$(jq -r .ride.state <<<"$RIDE")" = "matched" ] || fail "new ride was not matched"
[ "$(jq -r '.driver.id // empty' <<<"$RIDE")" != "" ] || fail "matched ride has no driver"
DRIVER=$(jq -r .driver.id <<<"$RIDE")
pass "ride created and matched to $DRIVER"

# --------------------------------------------- the illegal transition is 409

CODE=$(curl -s -o /tmp/illegal.json -w '%{http_code}' -X POST "$BASE/v1/rides/$ID/events" \
  -H 'content-type: application/json' -d '{"event":"completed"}')
[ "$CODE" = "409" ] || fail "completing an unstarted ride returned $CODE, expected 409"
grep -q "cannot accept" /tmp/illegal.json || fail "409 did not explain itself"
pass "completing an unstarted ride is refused with 409"

# ------------------------------------------------------- validation is 400

CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/rides" \
  -H 'content-type: application/json' -d '{
  "pickup":{"latitude":37.3297,"longitude":-121.9024},
  "dropoff":{"latitude":37.3639,"longitude":-121.9289},
  "pickupName":"A","dropoffName":"B","vehicleClass":"single","riders":6,"fareCents":1370}')
[ "$CODE" = "400" ] || fail "six riders in a single returned $CODE, expected 400"
pass "six riders in a four-seater is refused with 400"

# ---------------------------------------------------------- the happy path

for EVENT in arrived started completed; do
  STATE=$(curl -fsS -X POST "$BASE/v1/rides/$ID/events" \
    -H 'content-type: application/json' -d "{\"event\":\"$EVENT\"}" | jq -r .ride.state)
  pass "$EVENT -> $STATE"
done
[ "$STATE" = "completed" ] || fail "ride did not end completed"

HISTORY=$(curl -fsS "$BASE/v1/rides/$ID" | jq -r '[.ride.history[].event] | join(",")')
[ "$HISTORY" = "matched,arrived,started,completed" ] || fail "history was '$HISTORY'"
pass "history is matched,arrived,started,completed"

# ------------------------------------------------------- the car comes back

FREE=$(curl -fsS "$BASE/v1/drivers" | jq -r --arg d "$DRIVER" '.[] | select(.id==$d) | .isAvailable')
[ "$FREE" = "true" ] || fail "$DRIVER was not released after the ride"
pass "$DRIVER is available again"

echo
echo "all API checks passed"
