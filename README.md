# TaxiApp

> **The source code for this project is private.** This repository holds its documentation only. For code access, a demo or collaboration, reach me through [Sandeep Vijayarao](https://sandeepvijayarao.com).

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

The home screen carries a map with a pin on where you are. It does not ask for
location permission on sight — a prompt that fires the moment an app opens is
the one every rider has learned to refuse, and a refusal is sticky — so the
card waits to be asked unless permission is already granted. Tapping it opens
the planner with that place as the pickup.

Tap **Use my location** there and the app takes a fix and names the place it is
standing in. Type a destination and suggestions appear as you type; pick one,
and the app geocodes it, asks for a driving route, prices three ride types
against that route's real distance and duration, and draws the route on the
map. Pick a ride and the server creates it, matches the nearest free car of
that class, and tracks it through to drop-off. While the car is on its way the
map shows it closing on the pickup — that position comes from the server, not
from an animation on the phone. The ride screen shows the next turn, which is a
genuine instruction from the route.

**Account**, behind the person button, is where the rider's own things live:
a photo and a name if they want them, the address they signed up with and the
month they did it, **Your rides**,
their payment preference, and help. **Your rides** lists everything this
account has booked — upcoming bookings first, then the past, each with what it
cost and what became of it. **Payment** remembers a choice rather than taking
one: there is no card form here and there will not be one, because collecting a
card number means handling it, and the honest version of that screen hands the
whole job to Apple Pay or a provider's SDK. **Help** answers questions this app
can actually answer, and the fare answer is generated from the same constants
the app charges with, so it cannot quietly go out of date.

The name and the photo behave differently, and the profile screen says so.
The name goes to the server and comes back on every sign-in, on this phone or
any other. The photo is written to this device and goes no further: a photo is
a megabyte of binary needing multipart handling, a size cap, content-type
checks that do not trust the client, and somewhere to keep it — and this
server keeps accounts in a dictionary in memory, so "somewhere" would be a
heap that empties on restart. It is cleared on sign-out, because otherwise the
next person to sign in on the phone inherits the last one's face.

A ride can also be booked for later. The server holds it, unmatched, until its
time comes, and the app says so rather than claiming no cars are free — which
is what it used to say, because a ride with no driver has two quite different
meanings and the app only knew one. If every car really is busy, the ride joins
the queue and the app waits for the dispatcher instead of offering a Try again
that would book a second one.

## What is real and what is not

Being clear about this is the point, because "it works" means different things
for the two halves.

| Real | Simulated |
|---|---|
| Geocoding (`MKLocalSearch`) | The fleet: seven cars around San Jose |
| Address autocomplete (`MKLocalSearchCompleter`) | Where those cars start |
| The rider's own position (`CLLocationUpdate.liveUpdates`) | How a car moves: straight at the pickup, ten times too fast |
| Route distance and duration (`MKDirections`) | Minutes-until-pickup, fixed per ride class |
| Route geometry, drawn on the map | Driver names, plates and ratings |
| Turn-by-turn instructions (`MKRoute.steps`) | Ride progress, on a timer rather than GPS |
| Ride state transitions, server-side | Payment: the picker chooses a label and charges nothing |
| Driver matching by distance, re-run every second | |
| Scheduled rides, held server-side until due | |
| Accounts, bcrypt passwords, signed tokens | |
| The rider's name, stored server-side | The profile photo: this device only, never uploaded |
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
  LocationProvider.swift Where the rider is, once, on request
  DestinationSearch.swift Suggestions as you type
  CurrentLocationMap.swift The home screen's map, and when it may ask
  HistoryPage.swift      Everything this account has booked
  AccountPage.swift      The rider's own corner: who, rides, payment, help
  ProfilePicture.swift   The photo, on this device and nowhere else
  Keychain.swift         Where the session token lives
  Booking.swift          One @Observable object; the screens share it
  …Page.swift            Ten screens

TaxiServer/              Vapor package
  Sources/RideKit/       The domain. No web framework anywhere in it.
    RideState.swift      The state machine
    Dispatcher.swift     Nearest free car of the right class
    Geo.swift            Haversine
  Sources/TaxiServer/    Routes, DTOs, auth, and an actor holding state
    Store.swift          The state, and the dispatcher tick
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

### The dispatcher ticks

Matching used to happen in exactly one place — the moment a ride was created —
and that was the project's worst bug. A ride created when every car was busy
stayed `requested` for ever, because releasing a car did not make anything look
at the riders who were waiting for one.

`Store.tick` now runs once a second and does two things:

```swift
let waiting = rides.values
    .filter { $0.state == .requested && $0.isDue(at: now) }
    .sorted { $0.requestedAt < $1.requestedAt }   // oldest first
for ride in waiting { _ = try? match(ride.id, now: now) }
driveAssignedCars(elapsed: elapsed)
```

Oldest first, because without an ordering whoever the dictionary happens to
yield first wins and a rider can be skipped indefinitely. `isDue` is what makes
booking ahead work: a ride scheduled for later is stored and simply never
appears in `waiting` until its time.

`driveAssignedCars` walks every `matched` car towards its pickup. That is why
the car moves on the rider's map, and it is a lie in exactly one number: 110
m/s, ten times a real car in traffic, so a demo finishes while someone is still
watching it.

One loop in one process, because the whole server holds its state in memory.
The moment that stops being true, this becomes a job that several instances
must not run at once.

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
| `PATCH /v1/me` | token | sets or clears the rider's name |
| `GET /v1/drivers` | token | the whole fleet |
| `GET /v1/drivers/nearby?lat=&lon=&class=` | token | counts and the nearest car |
| `POST /v1/quotes` | token | prices a journey and signs the price |
| `POST /v1/rides` | token | redeems a quote, creates and matches; `scheduledFor` holds it |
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
cd TaxiServer && swift test          # 36 tests, ~2 ms
cd TaxiServer && ./Scripts/smoke.sh  # 43 checks against a running server
# 37 app tests
xcodebuild test -project TaxiApp.xcodeproj -scheme TaxiApp \
  -destination "platform=iOS Simulator,id=$DEVICE" -only-testing:TaxiAppTests
```

Seventy-three unit tests, all of them under a tenth of a second in total, because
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

And the dispatcher, which only exists over time and so cannot be unit-tested
end to end:

- The assigned car is measurably closer to the pickup three seconds later.
- A ride booked for an hour from now comes back `requested`, with no driver,
  and is still `requested` after the dispatcher has ticked past it twice.
- A pickup time already in the past is treated as now, not as an error: a slow
  network must not become something the rider cannot act on.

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

- **The waiting list is a linear scan, once a second.** A ride that finds no
  car is now picked up by `Store.tick` as soon as one frees, which is the fix
  for what used to be the worst bug here. What it is not is a dispatcher: it
  walks every ride in the dictionary on every tick, so the cost is rides times
  ticks, and at any real fleet size that is the wrong shape. A real one indexes
  waiting rides by area and wakes on a car becoming free rather than on a
  clock.
- **The rider's phone polls, because the server pushes nothing.** The car's
  position is re-read every two seconds while the driver is on the way: one
  request per rider per two seconds, and up to two seconds of staleness in
  what the map shows. The answer is a WebSocket, which the server does not
  have.
- **A waiting rider is told to wait, and nothing more.** No position in the
  queue, no estimate, and no notification: the app has to be open and on that
  screen. Push notifications are the answer and there is no APNs here.
- **Nobody offers the ride to a driver.** `tick` assigns a car; it does not ask
  one. Accept, decline, timeout and re-offer are where dispatch gets genuinely
  hard, and none of that is here.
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
