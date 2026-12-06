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

# A server left over from an earlier session answers /health exactly like the
# one this script is about to start, so without this check the script's own
# server dies on bind, every check runs against the stale binary, and the
# failure you eventually get names the wrong thing entirely. Found the hard
# way: a passing suite against yesterday's code.
if curl -fsS "$BASE/health" >/dev/null 2>&1; then
  fail "something is already listening on :${PORT} — stop it, or run with PORT=9100"
fi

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
kill -0 "$SERVER_PID" 2>/dev/null || fail "the server we started is gone, but :${PORT} is answering"


echo
echo "checks"

# ------------------------------------------------------------------- health
# Public, deliberately: a load balancer has no bearer token.

[ "$(curl -fsS "$BASE/health" | jq -r .status)" = "ok" ] || fail "health is not ok"
pass "health reports ok (and needs no token)"

# ------------------------------------------------------------ nothing for free
# Before anything else: prove the door is shut. Every check after this one
# would pass against a server with no auth at all, so this is the one that
# gives the rest their meaning.

CODE=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/v1/rides")
[ "$CODE" = "401" ] || fail "listing rides without a token returned $CODE, expected 401"
pass "no token is 401"

CODE=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/v1/rides" -H 'authorization: bearer not.a.token')
[ "$CODE" = "401" ] || fail "a junk token returned $CODE, expected 401"
pass "a junk token is 401"

# ---------------------------------------------------------------- registration

EMAIL="rider-$RANDOM-$RANDOM@example.test"
PASSWORD="correct-horse-battery-staple"

CODE=$(curl -s -o /tmp/weak.json -w '%{http_code}' -X POST "$BASE/v1/auth/register" \
  -H 'content-type: application/json' \
  --data-raw "{\"email\":\"$EMAIL\",\"password\":\"short\"}")
[ "$CODE" = "400" ] || fail "a five character password returned $CODE, expected 400"
pass "a too-short password is refused with 400"

SESSION=$(curl -fsS -X POST "$BASE/v1/auth/register" -H 'content-type: application/json' \
  --data-raw "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\"}")
TOKEN=$(jq -r .token <<<"$SESSION")
ACCOUNT=$(jq -r .accountID <<<"$SESSION")
[ -n "$TOKEN" ] && [ "$TOKEN" != "null" ] || fail "register returned no token"
pass "registered $ACCOUNT"

# The hash must never leave the server, in any field, under any name.
grep -qi 'password\|hash\|\$2[aby]\$' <<<"$SESSION" && fail "the session response mentions a password"
pass "the session response carries no password material"

CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/auth/register" \
  -H 'content-type: application/json' \
  --data-raw "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\"}")
[ "$CODE" = "409" ] || fail "registering a taken email returned $CODE, expected 409"
pass "a second registration of the same email is 409"

# ---------------------------------------------------------------------- login

CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/auth/login" \
  -H 'content-type: application/json' \
  --data-raw "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD-wrong\"}")
[ "$CODE" = "401" ] || fail "a wrong password returned $CODE, expected 401"
pass "a wrong password is 401"

# An address nobody registered must look exactly like a wrong password, or the
# endpoint tells an attacker which of your users exist.
UNKNOWN=$(curl -s -X POST "$BASE/v1/auth/login" -H 'content-type: application/json' \
  --data-raw '{"email":"nobody-here@example.test","password":"correct-horse-battery-staple"}')
WRONG=$(curl -s -X POST "$BASE/v1/auth/login" -H 'content-type: application/json' \
  --data-raw "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD-wrong\"}")
[ "$(jq -r .reason <<<"$UNKNOWN")" = "$(jq -r .reason <<<"$WRONG")" ] \
  || fail "an unknown email and a wrong password give different answers"
pass "an unknown email is indistinguishable from a wrong password"

# Case and stray whitespace must not make a second account.
UPPER=$(tr '[:lower:]' '[:upper:]' <<<"$EMAIL")
CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/auth/login" \
  -H 'content-type: application/json' \
  --data-raw "{\"email\":\" $UPPER \",\"password\":\"$PASSWORD\"}")
[ "$CODE" = "200" ] || fail "the same address in capitals returned $CODE, expected 200"
pass "email is normalised, so capitals and spaces are the same account"

AUTH=(-H "authorization: bearer $TOKEN")

# ------------------------------------------------------------------------ me
# The account screen reads this and nothing else, so the three fields it draws
# have to survive the round trip.

ME=$(curl -fsS "${AUTH[@]}" "$BASE/v1/me")
[ "$(jq -r .email <<<"$ME")" = "$EMAIL" ] || fail "/v1/me returned the wrong email"
SINCE=$(jq -r .memberSince <<<"$ME")
case "$SINCE" in
  [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T*Z) ;;
  *) fail "/v1/me gave memberSince as '$SINCE', which is not ISO 8601" ;;
esac
pass "/v1/me names the account and when it was opened"

# The one field that must never appear, whatever else changes here.
jq -e 'has("passwordHash") or has("password")' <<<"$ME" >/dev/null \
  && fail "/v1/me leaked password material"
pass "/v1/me carries no password material"

[ "$(jq -r '.displayName // "absent"' <<<"$ME")" = "absent" ] \
  || fail "a new account already has a display name"
pass "a new account has no name until it says one"

# -------------------------------------------------------------- display name
# The one thing about an account a rider can change. The id comes from the
# token, so there is no field here to point at somebody else's account.

NAMED=$(curl -fsS -X PATCH "${AUTH[@]}" "$BASE/v1/me" \
  -H 'content-type: application/json' --data-raw '{"displayName":"  Sandeep V  "}')
[ "$(jq -r .displayName <<<"$NAMED")" = "Sandeep V" ] \
  || fail "the name came back as '$(jq -r .displayName <<<"$NAMED")'"
pass "a name is trimmed and kept"

[ "$(jq -r .displayName <<<"$(curl -fsS "${AUTH[@]}" "$BASE/v1/me")")" = "Sandeep V" ] \
  || fail "the name did not survive to the next request"
pass "the name is still there on the next request"

# Logging in again must find the same account, not a copy without the name.
RELOGIN=$(curl -fsS -X POST "$BASE/v1/auth/login" -H 'content-type: application/json' \
  --data-raw "{\"email\":\"$EMAIL\",\"password\":\"$PASSWORD\"}")
[ "$(jq -r .displayName <<<"$RELOGIN")" = "Sandeep V" ] \
  || fail "signing in again lost the name"
pass "signing in again returns the name"

CODE=$(curl -s -o /dev/null -w '%{http_code}' -X PATCH "${AUTH[@]}" "$BASE/v1/me" \
  -H 'content-type: application/json' \
  --data-raw "{\"displayName\":\"$(printf 'x%.0s' $(seq 61))\"}")
[ "$CODE" = "400" ] || fail "a 61-character name returned $CODE, expected 400"
pass "a name over 60 characters is 400"

CODE=$(curl -s -o /dev/null -w '%{http_code}' -X PATCH "${AUTH[@]}" "$BASE/v1/me" \
  -H 'content-type: application/json' --data-raw '{"displayName":"Sam\nnot Sam"}')
[ "$CODE" = "400" ] || fail "a name with a line break returned $CODE, expected 400"
pass "a name with a line break is 400"

# Still the old name: a rejected change must not be a half-applied one.
[ "$(jq -r .displayName <<<"$(curl -fsS "${AUTH[@]}" "$BASE/v1/me")")" = "Sandeep V" ] \
  || fail "a rejected rename changed the name anyway"
pass "a rejected name leaves the old one alone"

CLEARED=$(curl -fsS -X PATCH "${AUTH[@]}" "$BASE/v1/me" \
  -H 'content-type: application/json' --data-raw '{"displayName":"   "}')
[ "$(jq -r '.displayName // "absent"' <<<"$CLEARED")" = "absent" ] \
  || fail "a blank name did not clear it"
pass "a blank name clears it"

CODE=$(curl -s -o /dev/null -w '%{http_code}' -X PATCH "$BASE/v1/me" \
  -H 'content-type: application/json' --data-raw '{"displayName":"Nobody"}')
[ "$CODE" = "401" ] || fail "renaming without a token returned $CODE, expected 401"
pass "renaming needs a token"

# -------------------------------------------------------------- availability

AVAIL=$(curl -fsS "${AUTH[@]}" "$BASE/v1/drivers/nearby?lat=37.3297&lon=-121.9024&class=single")
[ "$(jq -r .free <<<"$AVAIL")" -ge 1 ] || fail "no single free at Diridon"
[ "$(jq -r .free <<<"$AVAIL")" -le "$(jq -r .nearby <<<"$AVAIL")" ] || fail "free exceeds nearby"
pass "availability: $(jq -r .free <<<"$AVAIL") of $(jq -r .nearby <<<"$AVAIL") singles free"

# -------------------------------------------------------------------- quoting

QUOTE_BODY='{"pickup":{"latitude":37.3297,"longitude":-121.9024},
  "dropoff":{"latitude":37.3639,"longitude":-121.9289},
  "metres":10000,"seconds":1200,"vehicleClass":"single","riders":2}'

QUOTED=$(curl -fsS -X POST "$BASE/v1/quotes" "${AUTH[@]}" \
  -H 'content-type: application/json' -d "$QUOTE_BODY")
FARE=$(jq -r .fareCents <<<"$QUOTED")
QUOTE=$(jq -r .quote <<<"$QUOTED")

# 10 km, 20 min, single = (2.50 + 11.00 + 7.00) x 1.00 = 20.50
[ "$FARE" = "2050" ] || fail "10km/20min quoted $FARE cents, expected 2050"
pass "the server priced the journey at $FARE cents"

CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/quotes" "${AUTH[@]}" \
  -H 'content-type: application/json' \
  -d '{"pickup":{"latitude":37.3,"longitude":-121.9},"dropoff":{"latitude":37.4,"longitude":-121.9},
       "metres":500,"seconds":1,"vehicleClass":"single","riders":1}')
[ "$CODE" = "400" ] || fail "500 metres in one second returned $CODE, expected 400"
pass "an impossible journey is refused with 400"

CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/quotes" "${AUTH[@]}" \
  -H 'content-type: application/json' \
  -d '{"pickup":{"latitude":37.3,"longitude":-121.9},"dropoff":{"latitude":37.4,"longitude":-121.9},
       "metres":10000,"seconds":1200,"vehicleClass":"single","riders":6}')
[ "$CODE" = "400" ] || fail "six riders in a single returned $CODE, expected 400"
pass "six riders in a four-seater is refused with 400"

# ------------------------------------------------- a quote cannot be rewritten
# The whole reason quotes are signed. Flip one character of the payload and the
# signature stops matching.

TAMPERED="${QUOTE%.*}X.${QUOTE##*.}"
CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/rides" "${AUTH[@]}" \
  -H 'content-type: application/json' --data-raw "{
  \"pickup\":{\"latitude\":37.3297,\"longitude\":-121.9024},
  \"dropoff\":{\"latitude\":37.3639,\"longitude\":-121.9289},
  \"pickupName\":\"A\",\"dropoffName\":\"B\",\"quote\":\"$TAMPERED\"}")
[ "$CODE" = "401" ] || fail "a tampered quote returned $CODE, expected 401"
pass "a tampered quote is 401"

# ------------------------------------------------------- create and dispatch

RIDE=$(curl -fsS -X POST "$BASE/v1/rides" "${AUTH[@]}" -H 'content-type: application/json' \
  --data-raw "{
  \"pickup\":{\"latitude\":37.3297,\"longitude\":-121.9024},
  \"dropoff\":{\"latitude\":37.3639,\"longitude\":-121.9289},
  \"pickupName\":\"San Jose Diridon Station\",\"dropoffName\":\"SJC Airport\",
  \"quote\":\"$QUOTE\"}")

ID=$(jq -r .ride.id <<<"$RIDE")
[ "$(jq -r .ride.state <<<"$RIDE")" = "matched" ] || fail "new ride was not matched"
[ "$(jq -r '.driver.id // empty' <<<"$RIDE")" != "" ] || fail "matched ride has no driver"
DRIVER=$(jq -r .driver.id <<<"$RIDE")
pass "ride created and matched to $DRIVER"

# The ride is charged what the server quoted, not what anyone asked for.
[ "$(jq -r .ride.fareCents <<<"$RIDE")" = "$FARE" ] || fail "the ride fare is not the quoted fare"
[ "$(jq -r .ride.accountID <<<"$RIDE")" = "$ACCOUNT" ] || fail "the ride is owned by someone else"
pass "the ride carries the quoted fare and this account"

# ------------------------------------------------------ the car comes to you
# The dispatcher ticks once a second and walks every matched car towards its
# pickup. Two reads a few seconds apart must show it closer than it was.
#
# Squared degrees, not metres: the direction of the change is the whole claim,
# and comparing two numbers in jq beats reimplementing haversine in bash.

gap_to_pickup() {
  curl -fsS "${AUTH[@]}" "$BASE/v1/rides/$ID" | jq '
    (.driver.location.latitude  - 37.3297) as $dlat
    | (.driver.location.longitude + 121.9024) as $dlon
    | ($dlat * $dlat) + ($dlon * $dlon)'
}

BEFORE=$(gap_to_pickup)
sleep 3
AFTER=$(gap_to_pickup)
[ "$(jq -n --argjson a "$AFTER" --argjson b "$BEFORE" '$a < $b')" = "true" ] \
  || fail "the assigned car did not move closer to the pickup ($BEFORE -> $AFTER)"
pass "the assigned car moves towards the pickup"

# --------------------------------------------- the illegal transition is 409

CODE=$(curl -s -o /tmp/illegal.json -w '%{http_code}' -X POST "$BASE/v1/rides/$ID/events" \
  "${AUTH[@]}" -H 'content-type: application/json' -d '{"event":"completed"}')
[ "$CODE" = "409" ] || fail "completing an unstarted ride returned $CODE, expected 409"
grep -q "cannot accept" /tmp/illegal.json || fail "409 did not explain itself"
pass "completing an unstarted ride is refused with 409"

# ------------------------------------------------- another rider cannot touch it

INTRUDER=$(curl -fsS -X POST "$BASE/v1/auth/register" -H 'content-type: application/json' \
  --data-raw "{\"email\":\"intruder-$RANDOM-$RANDOM@example.test\",\"password\":\"$PASSWORD\"}")
ITOKEN=$(jq -r .token <<<"$INTRUDER")
IAUTH=(-H "authorization: bearer $ITOKEN")

# 404 and not 403: a 403 would confirm the id exists, which is how you walk a
# list of other people's rides.
CODE=$(curl -s -o /dev/null -w '%{http_code}' "${IAUTH[@]}" "$BASE/v1/rides/$ID")
[ "$CODE" = "404" ] || fail "reading another rider's ride returned $CODE, expected 404"
pass "another rider reading this ride gets 404, not 403"

CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/rides/$ID/cancel" "${IAUTH[@]}")
[ "$CODE" = "404" ] || fail "another rider cancelling returned $CODE, expected 404"
pass "another rider cannot cancel this ride"

[ "$(curl -fsS "${IAUTH[@]}" "$BASE/v1/rides" | jq 'length')" = "0" ] \
  || fail "a fresh account can see rides it did not book"
pass "a fresh account's ride list is empty"

# A quote belongs to the rider it was issued to.
CODE=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/v1/rides" "${IAUTH[@]}" \
  -H 'content-type: application/json' --data-raw "{
  \"pickup\":{\"latitude\":37.3297,\"longitude\":-121.9024},
  \"dropoff\":{\"latitude\":37.3639,\"longitude\":-121.9289},
  \"pickupName\":\"A\",\"dropoffName\":\"B\",\"quote\":\"$QUOTE\"}")
[ "$CODE" = "401" ] || fail "reusing another rider's quote returned $CODE, expected 401"
pass "a quote issued to one rider cannot be redeemed by another"

# A session token is not a quote and a quote is not a session token.
CODE=$(curl -s -o /dev/null -w '%{http_code}' "$BASE/v1/rides" -H "authorization: bearer $QUOTE")
[ "$CODE" = "401" ] || fail "a quote used as a session token returned $CODE, expected 401"
pass "a quote cannot be used as a session token"

# ---------------------------------------------------------- the happy path

for EVENT in arrived started completed; do
  STATE=$(curl -fsS -X POST "$BASE/v1/rides/$ID/events" "${AUTH[@]}" \
    -H 'content-type: application/json' -d "{\"event\":\"$EVENT\"}" | jq -r .ride.state)
  pass "$EVENT -> $STATE"
done
[ "$STATE" = "completed" ] || fail "ride did not end completed"

HISTORY=$(curl -fsS "${AUTH[@]}" "$BASE/v1/rides/$ID" | jq -r '[.ride.history[].event] | join(",")')
[ "$HISTORY" = "matched,arrived,started,completed" ] || fail "history was '$HISTORY'"
pass "history is matched,arrived,started,completed"

# ------------------------------------------------------- the car comes back

FREE=$(curl -fsS "${AUTH[@]}" "$BASE/v1/drivers" | jq -r --arg d "$DRIVER" '.[] | select(.id==$d) | .isAvailable')
[ "$FREE" = "true" ] || fail "$DRIVER was not released after the ride"
pass "$DRIVER is available again"

# ------------------------------------------------------------ booking ahead
# A ride for later is stored and left alone. It must not take a car now, and
# the dispatcher must keep leaving it alone every time it ticks.

LATER=$(date -u -d '+1 hour' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
     || date -u -v+1H +%Y-%m-%dT%H:%M:%SZ)

SCHEDULED=$(curl -fsS -X POST "$BASE/v1/rides" "${AUTH[@]}" -H 'content-type: application/json' \
  --data-raw "{
  \"pickup\":{\"latitude\":37.3297,\"longitude\":-121.9024},
  \"dropoff\":{\"latitude\":37.3639,\"longitude\":-121.9289},
  \"pickupName\":\"San Jose Diridon Station\",\"dropoffName\":\"SJC Airport\",
  \"quote\":\"$QUOTE\",\"scheduledFor\":\"$LATER\"}")

SID=$(jq -r .ride.id <<<"$SCHEDULED")
[ "$(jq -r .ride.state <<<"$SCHEDULED")" = "requested" ] || fail "a ride for later was matched at once"
[ "$(jq -r '.driver // "null"' <<<"$SCHEDULED")" = "null" ] || fail "a ride for later was given a car"
pass "a ride booked for later is held, not dispatched"

sleep 2
[ "$(curl -fsS "${AUTH[@]}" "$BASE/v1/rides/$SID" | jq -r .ride.state)" = "requested" ] \
  || fail "the dispatcher matched a ride that is not due yet"
pass "the dispatcher leaves it alone while it is not due"

curl -fsS -o /dev/null -X POST "$BASE/v1/rides/$SID/cancel" "${AUTH[@]}"

# A time that has already passed is a booking for now, not an error: a slow
# network must not turn into something the rider cannot act on.
PAST=$(date -u -d '-1 hour' +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
    || date -u -v-1H +%Y-%m-%dT%H:%M:%SZ)
STATE=$(curl -fsS -X POST "$BASE/v1/rides" "${AUTH[@]}" -H 'content-type: application/json' \
  --data-raw "{
  \"pickup\":{\"latitude\":37.3297,\"longitude\":-121.9024},
  \"dropoff\":{\"latitude\":37.3639,\"longitude\":-121.9289},
  \"pickupName\":\"A\",\"dropoffName\":\"B\",
  \"quote\":\"$QUOTE\",\"scheduledFor\":\"$PAST\"}" | jq -r .ride.state)
[ "$STATE" = "matched" ] || fail "a pickup time in the past left the ride $STATE, expected matched"
pass "a pickup time in the past is treated as now"

echo
echo "all API checks passed"
