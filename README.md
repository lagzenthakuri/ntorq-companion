<p align="center"><img src="docs/logo.png" width="128" alt="Ntorq Companion logo"></p>

# Ntorq Companion (iOS)

Independent, open-source iPhone companion for the TVS Ntorq Race XP SmartXonnect dashboard.
Not affiliated with or endorsed by TVS Motor Company.

Protocol background was studied from the Android project
[TVSRideCompanion](https://github.com/athulkrishna2015/TVSRideCompanion), with thanks to its author.
No code from it is included; this is an independent Swift implementation. See `Documentation/PROTOCOL.md`.

## Features (v1.0)

| Tab | What it does |
|---|---|
| **Home** | Auto-connects to the scooter (also in the background), live speed, current ride, today's totals, scooter health (battery V, engine/intake temperature, fuel bars, service reminder, check-engine code), find my scooter (where the phone was when the scooter disconnected, with one-tap walking directions in Google Maps or Apple Maps, your choice), send your own text to the dashboard |
| **Navigate** | Destination search and turn-by-turn on the dashboard (arrow, distance, instruction, street) and on a full-screen riding view (big next-turn banner, then-turn, arrival time, time and distance left), clear junction cues on the dashboard (`2ND LEFT` when side roads come first, `THEN RIGHT` when turns follow closely, `NOW LEFT` in the last 50 m, `EXIT 2 NOW` at roundabouts), spoken directions through earphones or a helmet headset (ducks music, works with the phone locked in a pocket), rerouting, Google Maps hand-off. Places can also come straight from Google Maps: Share → Copy a place there and tap Paste; the app routes to Google's exact pin. Places from Galli Maps (optional, with your own free token, kept in the Keychain) and Apple Maps. Routes from Apple Maps, or from OpenStreetMap (routing.openstreetmap.de) where Apple has no directions, as in Nepal; Nepali road names are converted to Latin letters for the dashboard |
| **Analytics** | Day / week / month / year: distance, rides, riding time, fuel estimate, growth vs the previous period, longest and average ride, speeds, riding days, most active day; full ride history with route map, manual correction and delete |
| **Fuel** | Refill log, actual mileage (full tank to full tank, partial refills included), petrol spending per month/year |
| **More** | In-app notifications, maintenance reminders (oil, service, filters, battery, tyres, brakes, insurance, tax), other expenses, settings, data & privacy (CSV export, route retention, delete location history / all data), technical log, about |

Also: incoming-call alert on the dashboard, warnings for low battery, overheating and check-engine codes.

**Used while you were away**: the scooter has no GPS, so the app can't follow it, but it notices afterwards.
When the phone reconnects it compares the first fresh dashboard reading with the one saved when the phone left:
extra distance (0.3 km or more), a reset trip meter, two or more fuel bars used, or the scooter found more than
150 m (beyond GPS error) from where it was parked. Rides the phone recorded itself in that time are counted as
yours, so riding with Bluetooth off isn't blamed on someone else. Events show on Home, in More → Used while away,
and as an iPhone notification; mark any as "That was me".

**Rides** are detected automatically: they start after 20 s above 8 km/h (5 s with the scooter connected) and end
after 10 minutes stopped, or 3 minutes after the scooter switches off. GPS fixes worse than 50 m and impossible
jumps are dropped, and wandering while stopped doesn't count. These values are starting points for real-road tuning.

**Privacy**: local-first. Everything is stored on the phone (SwiftData). No account, no server, no analytics.
Only searches and directions leave the phone: the search text and approximate location go to Apple Maps (and Galli Maps
if you added a token), and a route's start and destination go to Apple Maps or the OpenStreetMap routing service.

### What iOS does not allow

- Reading Google Maps' (or any other app's) directions: routes come from Apple Maps or OpenStreetMap instead.
- Reading WhatsApp / Instagram / SMS or any other app's notifications: only accessories with Apple's ANCS
  (smartwatches) get them, and the TVS dashboard doesn't support it.
- The caller's name: iOS only says a call is ringing.
- A live location for the scooter itself: it has no GPS. The app remembers where you parked instead.

## Code layout

```
Packages/NtorqProtocol/            pure Swift, tested on Linux (swift test)
  Sources/NtorqProtocol/           dashboard frames: keepalive, navigation, messages, telemetry, health
  Sources/RideCore/                ride detection, GPS stats, mileage, reports, maintenance schedule, formatting
NtorqCompanion/
  App/                             entry point, five tabs, wiring
  Bluetooth/                       ScooterLink (connection), ClusterWriter (the only code that sends)
  Location/                        LocationHub (the single GPS source), ParkingTracker
  Navigation/                      NavigationEngine (Apple Maps routes to dashboard steps)
  Rides/                           RideTracker (automatic recording), UsageWatcher (used while away)
  Data/                            SwiftData models, CSV export, retention, delete
  Alerts/                          in-app inbox, iPhone notifications, health warnings
  Design/                          dark theme tokens, shared components, arrow icons
  Features/                        screens
tools/make_logo.py                 draws the app icon
```

CI (`.github/workflows/ios.yml`) runs the protocol/ride tests on Linux, a send-guard that keeps all Bluetooth
writes in `ClusterWriter` and limited to known messages, and an unsigned iOS build.

## Development history

### Task 006: navigation and call alerts

The app now has three tabs:

- **Dashboard**: connect, send your own text, live scooter data.
- **Navigate**: search a destination, see the route (Apple Maps), tap **Start**. Each turn goes to the dashboard
  as arrow + distance + short instruction/street, updated as you ride; reroutes if you go off the route.
  **Google Maps voice** opens Google Maps to the same place for spoken directions while this app keeps feeding
  the dashboard in the background.
- **Settings**: incoming-call alert (dashboard shows INCOMING CALL while ringing), keepalive, technical log.

What iOS does not allow, and so is not in the app:
- Reading Google Maps' (or any other app's) directions. Routes come from Apple Maps instead.
- Reading WhatsApp / Instagram / SMS or any other app's notifications. Only accessories implementing Apple's
  notification service (ANCS, used by smartwatches) receive them, and the TVS dashboard does not.
- The caller's name or number (CallKit only says that a call is ringing).

Apple Maps road coverage in Nepal may be limited; if no route is found, that is the reason.

### Task 005: reliable sending + live data

**Task 004 result:** link stays up with the keepalive (75 s+), the dashboard shows the Bluetooth icon, and the
scooter streams data (~30 messages/s). `0x10` decodes: bytes 3..5 = 7415 = the 741.5 km the dashboard showed;
byte 6 = fuel bars; byte 12 = 0x80 when ignition came on. The navigation text did **not** appear; many sends were
dropped with "send buffer full".

**Task 005:** every send now waits for the dashboard to confirm it (one at a time, newest wins), so the app shows
**accepted / refused** counts and the refusal reason. Received data is logged only when it changes. Live speed,
distance, fuel and ignition are shown. A **Send as** switch adds a second text channel to try: **Message**
(`0x5B 0x4C` / `0x5B 0x63`, the caller-ID/notification rows).

### Test procedure
1. Start the engine-ready state (ignition ON, "Ignition: On" in the app), side stand down, parked.
2. Connect. Send as **Navigation** → Try HELLO → Show. Wait 10 s, photo of the dashboard. Note accepted/refused.
3. Stop. Switch to **Message** → Show. Wait 10 s, photo. Stop.
4. Share the technical log.

### Task 004: show your own text on the dashboard

The app is now three simple steps on one screen:

1. **Connect**: tap Connect, tap your scooter (named `TVS` + numbers). Next time it reconnects on its own.
   The connection is kept alive automatically (keepalive every 2 s).
2. **Show text on the dashboard**: type line 1 and line 2, pick an arrow and a distance, tap **Show on dashboard**.
   It is sent the way the official app sends navigation (control frame + text lines, every 1.5 s) until you tap **Stop**.
   The dashboard can only draw A–Z, 0–9 and `+ - < > ^`; the app shows what will actually be sent.
3. **From the scooter**: what the dashboard sends back.

The technical log (top-right icon) has the full timeline and a share button.

Allowed messages are limited to `Outbound` (keepalive, navigation control, navigation text) and CI fails if
that list changes or anything sends outside `ClusterWriter`.

### Test procedure
1. Force-quit TVS Connect Nepal. Scooter parked, ignition ON.
2. Connect. Check it stays "Connected" for more than 30 s.
3. Tap **Try: HELLO** → **Show on dashboard**. Photograph the dashboard.
4. Tap **Try: TAKE RIGHT** → **Update**. Photograph again. Try a different arrow and distance.
5. Tap **Stop**: does the dashboard return to normal?
6. Share the technical log.

### Task 003: keepalive test (superseded by Task 004)

**Task 002 result (2026 Race XP):** the dashboard advertises as `TVS…`, exposes the same TVS service
(`5456534D-…`, write `5352`, notify `5354`) as the Ntorq 125, and needs no iOS pairing. It sent one all-zero
frame, no handshake challenge and no telemetry, then dropped the link. It seems to wait for the phone to speak first.

**Task 003** adds a **"Send keepalive every 2 s"** switch, off by default. The keepalive is the frame the official app
sends every ~2 s: phone time, date, signal/battery bars. It is the only thing the app can send, enforced by CI
(`send-guard`: all sending lives in `ClusterWriter.swift`, from one call, and only `Keepalive.build` output).
Every log line now shows seconds since connecting.

### Test procedure
1. Force-quit **TVS Connect Nepal**. In iPhone Settings → Bluetooth, if the scooter is listed as connected,
   tap ⓘ → Disconnect (do not "Forget").
2. Ignition ON, scooter parked. Open Ntorq Companion → Scan → tap the scooter, keepalive **off**.
   Note the `+N.Ns` of the disconnect (baseline).
3. Turn keepalive **on**, connect again. Watch for: does it stay connected past the baseline? do green frames
   (telemetry) start? does the dashboard clock change or a phone/BT icon appear?
4. Share the exported log (it has exact timings) and a photo of the dashboard.

### Task 002: listen-only connection test (done)

**Goal:** prove an iPhone can connect directly to the Race XP dashboard and receive its data,
and capture the handshake challenge. **Nothing is sent to the scooter.** The only Bluetooth request
is the standard "enable notifications" that any BLE app makes. CI fails the build if a
`writeValue` call appears in the app.

### Layout
```
Packages/NtorqProtocol/   pure Swift: GATT UUIDs + inbound frame classifier (tests run on Linux)
NtorqCompanion/           SwiftUI + CoreBluetooth app
  Bluetooth/ScooterLink.swift   scan, connect, discover, subscribe, log
  Features/ConnectionView.swift single screen: status, devices, live log, share
project.yml               XcodeGen spec (the .xcodeproj is generated, not committed)
.github/workflows/ios.yml Linux tests + macOS build → unsigned IPA artifact
```

### Build without a Mac
1. On Linux (optional, needs a Swift toolchain): `swift test --package-path Packages/NtorqProtocol`
2. Push to GitHub. The `build` workflow tests, builds on a macOS runner and uploads
   `NtorqCompanion-unsigned-ipa`.
3. Download the artifact and sign and install it with your Apple ID through a sideloading tool
   (e.g. Sideloadly on Windows, or AltServer-Linux). A free Apple ID gives a 7-day certificate.
   You need to re-sign weekly, or pay for the Apple Developer Program to use TestFlight.

### Test procedure (scooter parked, stand down)
1. In iPhone Settings, Bluetooth: note whether the scooter is listed. **Close TVS Connect Nepal**
   (force-quit) so it isn't holding the dashboard.
2. Ignition ON. Open Ntorq Companion, then **Scan for scooter**. Turn on "Show all Bluetooth devices" if nothing
   TVS-looking appears.
3. Tap the scooter. Watch the log:
   - blue = services/characteristics found (is `5456534D-…` there?)
   - green = frames received (look for `CHALLENGE` and telemetry like `0x10 odometer/fuel/speed`)
   - red = errors (e.g. "Encryption is insufficient" means the cluster needs iOS pairing)
4. Leave it 60 s, then try ignition OFF/ON once while connected.
5. Tap the share icon and send me the log.

Expect the dashboard to eventually drop the link or show "disconnected", because we never answer the
challenge or send a keepalive. That is fine and is itself useful data (how many seconds it waits).

### Questions this answers (from Task 001)
1. Name / service UUID of the Race XP
2. Does it send the `0xF2` challenge? What lead byte?
3. Does iOS need to pair/bond first?
4. Which telemetry ids does it send?
5. How long until it drops an unanswered connection?

## License

MIT. See `LICENSE`.
