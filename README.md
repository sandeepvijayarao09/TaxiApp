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
| Driver matching by distance | |

Fares are computed from the real route. The arithmetic is a flat base plus
per-kilometre and per-minute rates, with no surge and no demand model.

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

| | |
|---|---|
| `GET /health` | ride count, free drivers |
| `GET /v1/drivers` | the whole fleet |
| `GET /v1/drivers/nearby?lat=&lon=&class=` | counts and the nearest car |
| `POST /v1/rides` | create, and match in the same step |
| `GET /v1/rides/:id` | the ride and its assigned driver |
| `POST /v1/rides/:id/events` | `matched` · `arrived` · `started` · `completed` · `cancelled` |
| `POST /v1/rides/:id/cancel` | shorthand for the commonest event |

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
cd TaxiServer && swift test          # 19 tests, ~1 ms
cd TaxiServer && ./Scripts/smoke.sh  # 10 checks against a running server
xcodebuild test -project TaxiApp.xcodeproj -scheme TaxiApp \
  -destination "platform=iOS Simulator,id=$DEVICE" -only-testing:TaxiAppTests
```

Thirty-two unit tests, all of them under ten milliseconds in total, because none
of them need a simulator or a socket. The two template UI tests take 38 seconds
between them and are excluded from CI for that reason.

`smoke.sh` is the one that earns its keep. It starts the server, books a ride,
and checks the things unit tests cannot see: that the state machine is actually
wired to the routes, that an illegal transition comes back as `409` and says
why, that six riders in a four-seater is a `400`, and that the car is released
when the ride ends. It runs identically on a laptop and in CI, so a red build is
reproducible with one command instead of a log and a guess.

## CI

Two jobs in parallel: the server on Linux in `swift:6.4.3-noble`, the app on the
`xcode-27` macOS runner.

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
- **No authentication.** Anyone who can reach the server can move anyone's ride.
- **No driver app.** The rider's phone posts `arrived` and `started`, which in a
  real system only a driver could claim.
- **The client sends the fare.** The server validates that it is positive and
  otherwise trusts it. Pricing belongs on the server, where the client cannot
  choose what it pays.
- **The contract types are duplicated** between `RideService.swift` and
  `RideKit`, because the app is an Xcode project and the server is a SwiftPM
  package. One shared package would delete half of `RideService.swift`.
- **No real location.** The pickup defaults to a place name rather than asking
  CoreLocation where the phone is.
