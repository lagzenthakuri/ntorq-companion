# Ntorq Companion (iOS)

Independent, open-source iPhone companion for the TVS Ntorq Race XP SmartXonnect dashboard.
Not affiliated with or endorsed by TVS Motor Company.

Protocol background was studied from the Android project
[TVSRideCompanion](https://github.com/athulkrishna2015/TVSRideCompanion), with thanks to its author.
No code from it is included; this is an independent Swift implementation. See `Documentation/PROTOCOL.md`.

## Task 002: listen-only connection test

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
