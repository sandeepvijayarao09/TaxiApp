# Connecting the real API — MapKit

Decision: **Apple MapKit**, not Google. No key, no billing, no account. The calls below
go over the network to Apple's servers, so this is a real API integration, not a mock.

You type every line. Everything in this document has been typechecked against your
installed SDK (`iPhoneSimulator27.2.sdk`) in both Swift 5 mode and with
`SWIFT_DEFAULT_ACTOR_ISOLATION: MainActor`, which is what your project sets.

---

## What changes

Today `ResultsPage` hardcodes two San Jose coordinates and three fixed prices, and
ignores the destination you typed. After this:

```
"SJC Airport"  →  MKLocalSearch   →  real coordinates
                  MKDirections    →  real distance + real drive time
                  Fare.price()    →  prices computed from that distance
```

Three new files, one rewritten view. Build them in this order — each one compiles and
is useful on its own.

---

## Step 1 — `Pricing.swift`

Pure data and arithmetic. **No `import SwiftUI`, no `import MapKit`.** This is the file
your tests will target, and the reason it can be tested without a simulator is that it
imports nothing that needs one.

```swift
import Foundation
import CoreLocation
```

### `struct Trip`

| Member | Type | Note |
|---|---|---|
| `start`, `end` | `CLLocationCoordinate2D` | where the route begins and ends |
| `meters` | `CLLocationDistance` | from the route, not guessed |
| `seconds` | `TimeInterval` | expected driving time |
| `kilometres` | `Double` | computed: `meters / 1000` |
| `minutes` | `Double` | computed: `seconds / 60` |

Make it `Equatable`. `CLLocationCoordinate2D` is **not** `Equatable`, so you must write
`==` yourself — compare `meters` and `seconds` only, and say so in a comment:

```swift
/// Two trips are the same journey if they cover the same distance in the same time.
/// `CLLocationCoordinate2D` is not `Equatable`, so the endpoints are deliberately
/// excluded from this comparison.
static func == (a: Trip, b: Trip) -> Bool { … }
```

### `enum RideKind: String, CaseIterable, Identifiable`

Cases `share`, `single`, `xl`. One switch per property, no stored data:

| Property | share | single | xl |
|---|---|---|---|
| `name` | "Share" | "Single" | "XL" |
| `icon` | `person.2.fill` | `car.fill` | `bus.fill` |
| `seats` | 2 | 4 | 6 |
| `multiplier` | 0.70 | 1.00 | 1.60 |
| `pickupMinutes` | 6 | 3 | 8 |

`pickupMinutes` is how long until a driver reaches *you*. It is not derivable from the
route, so it stays a constant until there is a dispatch service. Document that.

### `enum Fare`

A namespace of constants plus one function. No instances.

```
base          $2.50
perKilometre  $1.10
perMinute     $0.35
minimum       $5.00

price = max(minimum, round2((base + perKilometre·km + perMinute·min) · multiplier))
```

```swift
/// The fare for one ride type on one trip.
/// - Returns: dollars, rounded to cents, never below ``minimum``.
static func price(for kind: RideKind, on trip: Trip) -> Double
```

Round with `(raw * 100).rounded() / 100`. Apply the minimum **after** rounding.

### `struct RideOption: Identifiable, Hashable`

Stores only `kind` and `price`; forwards `name`, `icon`, `seats`, `pickupMinutes` to
`kind`. `id` is `kind.rawValue` — a stable `String`, not a fresh `UUID()`. Your current
`RideOption` uses `let id = UUID()`, which means a new identity on every rebuild of the
view; that is a selection bug waiting to happen.

One factory:

```swift
/// Every ride type, priced for this trip, in menu order.
static func all(for trip: Trip) -> [RideOption]
```

---

## Step 2 — `TripPlanner.swift`

The network layer. Protocol first, so the view never names MapKit.

```swift
import Foundation
import MapKit
```

### `enum TripError: LocalizedError`

Cases `placeNotFound(String)` and `noRoute`. Implement `errorDescription` — that string
is what the user reads when the lookup fails, so write it for a person:
`Couldn't find "Atlantis."` and `No driving route between those two places.`

### `protocol TripPlanner: Sendable`

```swift
/// Turns two place names into a real route.
protocol TripPlanner: Sendable {
    func plan(from start: String, to destination: String) async throws -> Trip
}
```

### `struct MapKitTripPlanner: TripPlanner`

Two private steps, both `async throws`.

**Geocode.** Build the request, set the query, start the search, take the first hit:

```swift
let request = MKLocalSearch.Request()      // NOT MKLocalSearchRequest — renamed in Swift 4.2
request.naturalLanguageQuery = query
let response = try await MKLocalSearch(request: request).start()
```

Throw `.placeNotFound(query)` when `response.mapItems` is empty.

**Route.** `MKDirections.Request()`, set `source` and `destination` to the two
`MKMapItem`s, set `transportType = .automobile`, then:

```swift
let response = try await MKDirections(request: request).calculate()
guard let route = response.routes.first else { throw TripError.noRoute }
```

Read `route.distance` (metres) and `route.expectedTravelTime` (seconds) into your `Trip`.

**Two API traps**, both of which I hit while checking this:
- `MKLocalSearchRequest` is a hard error, not a warning. It is `MKLocalSearch.Request`.
- `mapItem.placemark` is **deprecated as of iOS 26**. Use `mapItem.location.coordinate`.

### `struct StubTripPlanner: TripPlanner`

A fake with two stored properties: a `trip` defaulting to roughly Diridon → SJC
(11 200 m, 1 080 s) and an optional `failure: TripError?`. `plan` throws `failure` if
set, otherwise returns `trip`. No network, no delay.

This is what makes previews instant and tests possible. It is six lines and it is the
most valuable thing in this document.

---

## Step 3 — rewrite `ResultsPage`

Add one property so the planner can be swapped:

```swift
var planner: TripPlanner = MapKitTripPlanner()
```

Replace the hardcoded `pickup`/`dropoff`/`options` with one state machine:

```swift
private enum Phase {
    case loading
    case ready(Trip, [RideOption])
    case failed(String)
}
@State private var phase: Phase = .loading
```

Body becomes a `Group` with a `switch` over `phase`:

| Phase | Shows |
|---|---|
| `.loading` | `ProgressView("Finding a route…")` |
| `.failed(let message)` | `ContentUnavailableView("No route", systemImage: "map", description: Text(message))` |
| `.ready(let trip, let options)` | your existing map + list + payment + button |

Attach `.task { await load() }` to the `Group`, and write:

```swift
/// Asks the planner for a route and turns it into priced options.
/// Runs when the view first appears; never throws — failures become ``Phase/failed``.
private func load() async {
    phase = .loading
    do {
        let trip = try await planner.plan(from: start, to: destination)
        phase = .ready(trip, RideOption.all(for: trip))
    } catch {
        phase = .failed(error.localizedDescription)
    }
}
```

In the loaded branch, feed the map from the trip instead of the constants:

```swift
Marker(start, coordinate: trip.start).tint(.green)
Marker(destination, coordinate: trip.end).tint(.red)
```

That also clears the third error from the review — `start` stops being a parameter you
accept and discard. Add a line under the map showing what the API returned:

```swift
Text("\(trip.kilometres, specifier: "%.1f") km · \(Int(trip.minutes)) min drive")
```

Finally, replace the force unwrap on the button title. `selected!.name` is safe today
only because the ternary guards it; write it so it cannot be unsafe:

```swift
Button(selected.map { "Select \($0.name)" } ?? "Choose a ride") { confirmed = true }
```

Two previews, both using the stub, both instant:

```swift
#Preview("Loaded")   { … planner: StubTripPlanner() … }
#Preview("No route") { … planner: StubTripPlanner(failure: .placeNotFound("Atlantis")) … }
```

---

## Step 4 — one thing you must change in `SearchView`

`start` defaults to the literal string `"Current location"`. `MKLocalSearch` will not
find a place by that name, so every lookup throws `.placeNotFound("Current location")`
until you either type over it or change the default to a real place —
`"San Jose Diridon Station"` works.

Real current location means `CLLocationManager`, an authorisation prompt, and an
`NSLocationWhenInUseUsageDescription` key in the Info settings. That is a separate
step; don't fold it into this one.

---

## Step 5 — the tests, which is the part that matters on Tuesday

`TaxiAppTests.swift` is still `@Test func example() async throws { }`. Replace it.
Everything below runs in milliseconds with no simulator UI and no network, because
`Pricing.swift` imports nothing that needs them.

```swift
import Testing
import CoreLocation
@testable import TaxiApp
```

| Test | Assert |
|---|---|
| `shareIsCheaperThanSingle` | `Fare.price(for: .share, on: t) < Fare.price(for: .single, on: t)` |
| `xlIsDearestOfTheThree` | XL ≥ every other kind |
| `shortTripHitsTheMinimumFare` | a 100 m / 60 s trip prices at exactly `Fare.minimum` |
| `priceRisesWithDistance` | 20 km costs more than 5 km, same duration |
| `priceIsRoundedToCents` | `price * 100` equals its own `.rounded()` |
| `allOptionsAreReturnedInMenuOrder` | `RideOption.all(for:).map(\.kind) == [.share, .single, .xl]` |
| `optionIDsAreStableAcrossCalls` | two calls to `all(for:)` give equal `id`s |

Then two using the stub, which is why the stub exists:

| Test | Assert |
|---|---|
| `plannerFailureIsReportedNotCrashed` | `StubTripPlanner(failure: .noRoute).plan(…)` throws `TripError.noRoute` |
| `knownTripProducesThreeOptions` | stub trip → `RideOption.all` has 3 entries, all priced above `Fare.minimum` |

### The intentional bug

Your spec asks for one. Put it in `Fare.price` and make it a plausible one, not a
silly one — swap `perKilometre` and `perMinute`:

```swift
let raw = (base + perMinute * trip.kilometres + perKilometre * trip.minutes) * kind.multiplier
```

The app still runs. The map still draws. Prices still look like money. Nothing crashes.
`shareIsCheaperThanSingle` still passes, because the multiplier ordering is untouched.
`priceRisesWithDistance` is the one that fails, because distance is now being charged at
the per-minute rate.

That is the story to tell Casey: not "I wrote tests", but "I wrote a test that caught a
bug no amount of looking at the screen would have shown me, and it ran in CI in under a
second without booting a simulator."

---

## Verifying each step from the terminal

```bash
DEVICE=$(xcrun simctl list devices available | grep -oE '\(([0-9A-F-]{36})\)' | head -1 | tr -d '()') && xcodebuild -project TaxiApp.xcodeproj -scheme TaxiApp -destination "platform=iOS Simulator,id=${DEVICE:?no simulator}" build
```

```bash
DEVICE=$(xcrun simctl list devices available | grep -oE '\(([0-9A-F-]{36})\)' | head -1 | tr -d '()') && xcodebuild -project TaxiApp.xcodeproj -scheme TaxiApp -destination "platform=iOS Simulator,id=${DEVICE:?no simulator}" test
```

Discover the device, never hardcode a name. I hardcoded `iPhone 17 Pro` earlier in this
project and the build hung on `Supported platforms … is empty`, because no such
simulator exists on your Mac. `${DEVICE:?…}` makes that failure loud instead of silent.
