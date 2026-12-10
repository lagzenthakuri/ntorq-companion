# Ntorq Companion (iOS) — Task 001 protocol notes

Source studied: github.com/athulkrishna2015/TVSRideCompanion @ 7e6fc94 (2026-12-09). Read only, nothing sent to the scooter.
File references below are relative to `TVSRideCompanion/app/src/main/java/dev/tvsopen/`.

## 1. Licence of the reference project

- TVSRideCompanion is CC BY-NC 4.0. These notes are an independent write-up of protocol facts
  (UUIDs, byte layouts) observed in it; no code or prose is copied, and the project is credited.
- Its own `docs/PROTOCOL.md` is gitignored (not published); the protocol was read from its source.

## 2. GATT (Bluetooth LE) — `protocol/Constants.kt` (object `Gatt`)

| Item | Value |
| --- | --- |
| Service | `5456534D-5647-5341-5342-454E544F5251` (same for Ntorq, Jupiter, Apache, iQube) |
| Write characteristic | `00005352-0000-1000-8000-00805f9b34fb`, write **without response** |
| Read/notify characteristic | `00005354-0000-1000-8000-00805f9b34fb`, subscribe for notifications |
| MTU requested | 512 (iOS negotiates MTU itself, so we can't request it; frames are 20 bytes anyway) |
| Auto-connect | off for Ntorq |
| Scan match | advertised name containing `NTORQ` → treated as "Ntorq 125 Race" (`VehicleModel.detect`) |

Android also creates an OS-level bond (`transport/ScooterPairing.kt`). On iOS, bonding happens
implicitly when the peripheral demands encryption, so we need to test whether the cluster asks for it.

## 3. Connection sequence (`transport/ScooterBleService.kt`)

1. Scan, then connect.
2. Request MTU (skipped on iOS), then discover services.
3. Enable notifications on the read characteristic.
4. Cluster sends a **challenge** frame: start `0x9A`/`0x9B`, id `0xF2`, bytes 2..17 = 16-byte challenge.
5. Reply with the **unlock response** (`protocol/Handshake.kt`):
   - AES-128-CTR, NoPadding, key = static key hardcoded in the official TVS app (`HandshakeKey.OFFICIAL`),
     IV = the challenge, plaintext = the challenge.
   - Frame: `0x9A 0xF1` + 16 encrypted bytes + `0x00` + `0xFF` at index 19 (20 bytes).
   - The project itself notes this is not real security (it relates to CVE-2024-35537), just protocol
     fidelity. iOS: CommonCrypto `kCCModeCTR` or a tiny AES-CTR via CryptoKit-free code.
6. Start the **keepalive** every ~2 s.

## 4. Frames (all 20 bytes, terminator `0xFF` at [19])

### Keepalive / mobile data `0x5B 0x4A` — `protocol/Keepalive.kt`
| Byte | Meaning |
| --- | --- |
| 2 | signal + battery bars packed as two decimal digits read as hex (3,4 → `0x34`) |
| 3 | overspeed alert km/h (0 = off) |
| 4 | ambient temp + 40, or 0 |
| 5 | constant `2` |
| 6–9 | hour (12-h, midnight = 12), minute, second, AM=0/PM=1 |
| 10 | missed calls |
| 12–14 | day, month, year mod 100 |
| 17 | find-my-scooter flag |
| 18 | 0 — **no checksum** |

### Navigation control `0x5A 0x4E` (no checksum, big-endian)
| Byte | Meaning |
| --- | --- |
| 2–3 | distance to next turn, m (uint16, saturates at `0xFFFF`) |
| 4–5 | remaining time, min (uint16) |
| 6–8 | remaining distance, m (uint24; if ≤0 reuse distance-to-turn) |
| 9 | maneuver / pictogram id (`protocol/Pictogram.kt`) |
| 10 | number of text rows in use (1 or 2) |
| 11 | active flag (1 = navigating) |

### Navigation text `0x5B 0x4F` (line 1) and `0x5B 0x50` (line 2)
- Bytes 2–18: 17 bytes of ASCII, zero-padded. Clamp by **bytes**, not characters.
- The Ntorq display shows **10 chars on line 1 and 12 on line 2**. Line 1 = maneuver, line 2 = street/ETA.
- Longer text "rolls" one window per send. Compression rules live in `nav/NavShortCodes.kt`
  (`Turn left` → `LFT`, `Road` → `Rd`, …).

### Checksum (only frames that declare one)
`255 - (sum(bytes[0..n-1]) % 256)`. **Nav frames and keepalive have none.**

## 5. Pictograms (`protocol/Pictogram.kt`)
- Uses the official TVS app's table: e.g. 0 = left, 7 = straight, 8 = destination, 41 = U-turn,
  65–71 = roundabout exits (clockwise, 45° steps).
- A conflicting table exists from the Jupiter project. If arrows render wrong on the Race XP, try that one.

## 6. What's proven vs open

Proven: GATT layout, frame shapes (on Jupiter); control and text frames seen on an **Ntorq 125** (2026-10-13).

Open, and the questions for **our 2026 Race XP**:
1. Does its advertised name contain `NTORQ`, and does it expose service `5456534D-…`?
2. Does it send the `0xF2` challenge and accept the official-key response?
3. Does it need iOS bonding/encryption before the write characteristic accepts data?
4. How does it lay 17 bytes across the 10/12-char rows (wrap, scroll, truncate)?
5. Which pictogram table does it use?
6. Big- or little-endian nav control bytes? (code assumes big-endian; repo flags it as unverified)
7. Does it stay connected while the official TVS Connect app is also paired? (likely one central at a time)

## 7. Useful extras in the repo
- `tools/decode-snoop.py`: decodes Android HCI snoop logs. An Android phone running TVS Connect
  can capture real Race XP traffic, the safest way to answer the questions above without sending anything.
- `athulkrishna2015/ntorq-console` (separate repo): a software clone of the cluster acting as a
  BLE peripheral. It lets us test the iOS app without the scooter.
- `docs/CAPTURE.md`: their capture procedure.

## 8. iOS / Swift mapping (for Task 002)
| Android | iOS |
| --- | --- |
| `BluetoothLeScanner` | `CBCentralManager.scanForPeripherals(withServices: [serviceUUID])` |
| `connectGatt` / `discoverServices` | `connect`, `discoverServices`, `discoverCharacteristics` |
| `setCharacteristicNotification` + CCCD | `setNotifyValue(true, for:)` |
| `WRITE_TYPE_NO_RESPONSE` | `writeValue(_:for:type: .withoutResponse)` (respect `canSendWriteWithoutResponse`) |
| foreground service | `bluetooth-central` background mode + state restoration |
| `javax.crypto` AES/CTR | CommonCrypto `CCCryptorCreateWithMode(kCCModeCTR)` |
