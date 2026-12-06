# TaxiApp

A ride-hailing app and the dispatch server behind it, both in Swift.

The iOS client is SwiftUI. The server is Vapor. Routing is real — distances,
durations and turn instructions come from MapKit, not from a fixture. Dispatch
is real logic over a fake fleet: there are no actual drivers, but the matching,
the ride lifecycle and the HTTP contract work the way they would with them.

[![CI](https://github.com/sandeepvijayarao09/TaxiApp/actions/workflows/ci.yml/badge.svg)](https://github.com/sandeepvijayarao09/TaxiApp/actions/workflows/ci.yml)

---

## What it does

```
Home ──▶ Search ──▶ Results ──▶ Confirmation ──▶ Finding a driver
                                                        │
                                   Ride ◀── Driver on the way
```

Type a destination and the app geocodes it, asks for a driving route, prices
three ride types against that route's real distance and duration, and draws the
route on the map. Pick one and the server creates the ride, matches the nearest
free car of that class, and tracks it through to drop-off. The ride screen shows
the next turn, which is a genuine instruction from the route.

## What is real and what is not

Being clear about this is the point, because "it works" means different things
for the two halves.

| Real | Simulated |
|---|---|
| Geocoding (`MKLocalSearch`) | The fleet: seven cars around San Jose |
| Route distance and duration (`MKDirections`) | Driver positions, which never move |
| Route geometry, drawn on the map | Minutes-until-pickup, fixed per ride class |
| Turn-by-turn instructions (`MKRoute.steps`) | Driver names, plates and ratings |
| Ride state transitions, server-side | Ride progress, on a timer rather than GPS |
| Driver matching by distance | Payment: the picker chooses a label and charges nothing |
| Accounts, bcrypt passwords, signed tokens | |
| Server-side pricing, signed so it cannot be edited | |

Fares are computed from the real route, by the server. The arithmetic is a flat
base plus per-kilometre and per-minute rates, with no surge and no demand
model.

## How it is put together

```
TaxiApp/                 SwiftUI client, iOS 26+
  Models.swift           Trip, RideKind, Fare, RideOption — no SwiftUI, no MapKit
  TripPlanner.swift      The only file that imports MapKit
  RideService.swift      The only file that talks to the server
  Booking.swift          One @Observable object; the screens share it
  …Page.swift            Seven screens

TaxiServer/              Vapor package
  Sources/RideKit/       The domain. No web framework anywhere in it.
    RideState.swift      The state machine
    Dispatcher.swift     Nearest free car of the right class
    Geo.swift            Haversine
  Sources/TaxiServer/    Routes, DTOs, and an actor holding state
  Scripts/smoke.sh       Drives a whole ride over HTTP
```

Two rules shape all of it.

**The domain imports nothing that needs a screen or a socket.** `Models.swift`
and `RideKit` pull in Foundation and little else, so their tests run in
milliseconds with no simulator, no network and no database. Everything that
needs those lives in a thin layer above.

**Nothing assigns a ride state directly.** `Ride.state` is `private(set)` and
the only way through is `RideState.applying(_:)`:

```swift
case (.requested,  .matched):   return .matched
case (.matched,    .arrived):   return .arrived
case (.arrived,    .started):   return .inProgress
case (.inProgress, .completed): return .completed
default: throw IllegalTransition(from: self, event: event.name)
```

Completing a ride nobody started is not a bug waiting to be caught in review —
it cannot be expressed. The HTTP layer turns the throw into a `409` with a
readable reason, rather than a `500` or, worse, a silent success.

## The API

The server listens on `8099`. State is held in an actor, in memory, so a restart
forgets every ride.

Everything but `/health` and the two auth routes needs
`Authorization: Bearer <token>`. That is a route group rather than a check in
each handler, so a new endpoint cannot forget it.

| | | |
|---|---|---|
| `GET /health` | public | ride count, free drivers |
| `POST /v1/auth/register` | public | makes an account, returns a token |
| `POST /v1/auth/login` | public | returns a token |
| `GET /v1/me` | token | who the token belongs to |
| `GET /v1/drivers` | token | the whole fleet |
| `GET /v1/drivers/nearby?lat=&lon=&class=` | token | counts and the nearest car |
| `POST /v1/quotes` | token | prices a journey and signs the price |
| `POST /v1/rides` | token | redeems a quote, creates and matches |
| `GET /v1/rides` | token | your rides, not everyone's |
| `GET /v1/rides/:id` | token | the ride and its assigned driver |
| `POST /v1/rides/:id/events` | token | `matched` · `arrived` · `started` · `completed` · `cancelled` |
| `POST /v1/rides/:id/cancel` | token | shorthand for the commonest event |

### Why booking takes two calls

The client sends the route and the server sends back a price **and a signature
over it**. Booking then redeems that signed quote instead of naming a fare.

The server cannot price a journey by itself: it has the two coordinates, but
the distance between them by road is not the distance between them in a
straight line, and only the app talked to the directions API. So the client
still supplies the route — and gets no say in what it costs. The quote also
carries the account it was issued to and expires in two minutes, so it cannot
be passed to another rider or kept until the price changes.

```console
$ curl -s "localhost:8099/v1/drivers/nearby?lat=37.3297&lon=-121.9024&class=single"
{
  "free" : 3,
  "nearby" : 3,
  "nearestMetres" : 115
}
```

## Running it

The server:

```bash
cd TaxiServer && swift run TaxiServer
```

The app, from Xcode, or from a terminal without hardcoding a device:

```bash
DEVICE=$(xcrun simctl list devices available | grep -oE '\(([0-9A-F-]{36})\)' | head -1 | tr -d '()') && xcodebuild -project TaxiApp.xcodeproj -scheme TaxiApp -destination "platform=iOS Simulator,id=${DEVICE:?no simulator found}" build
```

The simulator shares the Mac's network stack, so the app reaches the server at
`localhost` with nothing else to configure. Without the server running, routing
and pricing still work; the booking stops at "couldn't reach dispatch".

## Tests

```bash
cd TaxiServer && swift test          # 29 tests, ~2 ms
cd TaxiServer && ./Scripts/smoke.sh  # 28 checks against a running server
xcodebuild test -project TaxiApp.xcodeproj -scheme TaxiApp \
  -destination "platform=iOS Simulator,id=$DEVICE" -only-testing:TaxiAppTests
```

Forty-six unit tests, all of them under a tenth of a second in total, because
none of them need a simulator or a socket. The two template UI tests take 38 seconds
between them and are excluded from CI for that reason.

`smoke.sh` is the one that earns its keep. It starts the server, registers two
riders, books a ride and checks the things unit tests cannot see. Some of it is
plumbing: that the state machine is wired to the routes, that an illegal
transition comes back as `409` and says why, that six riders in a four-seater
is a `400`, that the car is released when the ride ends.

The rest is the security surface, which is only ever true end to end:

- No token, and a junk token, are both `401`.
- An unknown email and a wrong password give a **byte-identical** answer, so
  the endpoint cannot be used to discover who has an account.
- A quote with one character changed is `401`.
- A quote issued to one rider, redeemed by another, is `401`.
- A quote used as a session token is `401` — the two are signed for different
  purposes and the signer checks which.
- Another rider reading or cancelling your ride gets `404`, **not** `403`: a
  403 would confirm the id exists, which is how someone walks a list of other
  people's rides.
- The booked ride carries the quoted fare, not a number the client chose.

It runs identically on a laptop and in CI, so a red build is reproducible with
one command instead of a log and a guess.

## CI

Three jobs in parallel: the server on Linux in `swift:6.4.3-noble`, the app on
the `xcode-27` macOS runner, and a Release archive on the same runner.

The Release job exists because the other two build Debug, and Release is a
different compiler in every way that matters — optimiser on, dead code
stripped, `assert` compiled out. It archives unsigned, checks the archive
carries a dSYM and prints its UUID, then keeps the symbols for 14 days. A crash
report is a list of addresses until it meets the dSYM whose UUID matches the
binary that produced it. It stops short of an IPA: that needs an Apple
Developer account and certificates in secrets, and faking the last step would
be worse than not taking it.

Two things in the workflow are there because they failed first.

The runner carries several iOS simulator runtimes side by side and does not list
them newest-first, so the job sorts by version and takes an iPhone from the
newest rather than taking `[0]`. Taking the first one worked on a laptop with a
single runtime installed and failed immediately on a machine with three.

`set -o pipefail` sits before `xcodebuild | xcbeautify`. Without it the
pipeline's exit status is the formatter's, which is always zero, and the build
goes green over failing tests.

## Deliberately not done

- **A ride nobody can serve waits forever.** Matching runs in exactly one
  place, `Store.createRide`. A ride created when no car is free is stored as
  `requested` and nothing ever looks at it again — releasing a car on cancel or
  completion does not re-run the dispatcher. The app handles its own half of
  this, showing a "no cars" screen with a Try again button, but each tap creates
  another abandoned ride. Measured against a live server: with the three
  `single` cars busy, five taps leave five `requested` rides, and all five are
  still `requested` after a car frees up. The fix is a queue the dispatcher
  drains whenever a car becomes available, which is where the genuinely hard
  problems in dispatch start.
- **No persistence.** Rides live in memory. Swapping in Postgres is a change to
  `Store.swift` and nothing else, because nothing outside it touches the data.
- **Accounts are in memory, like everything else.** A restart forgets every
  rider. So does the signing key when `TAXI_TOKEN_SECRET` is unset, which
  invalidates every token — deliberate, because the alternative is a default
  secret, and a default secret is how a signing key reaches production.
- **No rate limiting, and that is the real gap.** Bcrypt makes each guess
  expensive, but nothing stops a client making them all night, and nothing
  locks an account out. Of everything missing from auth here, this is the one
  that matters first under attack.
- **A token cannot be revoked before it expires.** Signing out forgets the
  token on the device; it does not stop a copy taken off the device. Revocation
  needs a denylist, or short access tokens plus a refresh token — and both need
  storage. No MFA, no email verification, no password reset either.
- **No driver app.** The rider's phone posts `arrived` and `started`, which in a
  real system only a driver could claim.
- **The client still sends the route, even though it no longer sends the
  fare.** The server signs the price so it cannot be rewritten, but it is
  pricing a distance it was told. A client that lies plausibly — say 2 km for a
  20 km trip — still gets a cheap ride. Closing that means the server doing its
  own routing, which means a routing engine and an API bill. `Fare.isPlausible`
  only rejects the obvious: zero distances, and anything averaging over
  200 km/h.
- **Payments are not implemented at all.** The payment picker chooses a label.
  Nothing is authorised, captured or refunded, and there is no card anywhere in
  this project by design: a real integration hands the card to Apple Pay or a
  provider SDK and the app only ever sees a token. Building a form that
  collects card numbers would have been easy and wrong.
- **The contract types are duplicated** between `RideService.swift` and
  `RideKit`, because the app is an Xcode project and the server is a SwiftPM
  package. One shared package would delete half of `RideService.swift`.
- **No real location.** The pickup defaults to a place name rather than asking
  CoreLocation where the phone is.
