# Apex OBD

An Android OBD2 app (Flutter) for an ELM327-compatible adapter: live gauges,
fault codes, GPS lap timer, and trip/track logging. A built-in demo car makes
every feature usable without an adapter.

## Features

| Tab | What it does |
| --- | --- |
| Dashboard | RPM and speed dials plus a configurable grid of 40 standard PIDs and 3 calculated values (fuel flow, economy, boost). Only PIDs your car reports as supported are offered. |
| Track | GPS lap timer against a start/finish line you mark while driving. Crossing times are interpolated between GPS fixes. Shows live delta to your best lap, last/best lap, a live map and a lap list. Works with GPS alone, no adapter needed. |
| Codes | Reads stored, pending and permanent codes from every module, with descriptions. Also shows the freeze frame, check-engine light state and emissions readiness monitors. Clear codes asks for confirmation first. |
| Logs | Each recording is a CSV (5 rows/s: GPS + engine data) plus a summary: distance, time, average/top speed, fuel used, economy, max RPM/coolant, laps. Share the CSV from the detail page. |

The record button is in the top bar on every tab.

### Head-unit mode

On a landscape screen at least tablet-sized (an Android head unit or a
tablet), the app opens straight into a full-screen dash. Swipe sideways to
switch between the three dash pages:

| Page | What it shows |
| --- | --- |
| Head-unit dash | RPM arc, big speed, coolant and oil, up to 12 configurable tiles. Tiles turn amber/red at warning/danger thresholds, a banner names the worst one, and if the link drops the last values stay on screen dimmed. |
| GT3 race dash | Shift lights, gear (learned from RPM/speed and remembered per car), lap time / last / best, live delta to best, fuel laps, and engine panels. The DISPLAY panel has TRACK/STREET presets, six configurable slots, shift point, tank size, start/finish line controls and recording. |
| Premium MFD | ENGINE: boost, oil and coolant dials with peak (MAX) values and RESET, plus intake, fuel and battery readouts. DRIVING: G-force plot (worked out from speed changes and GPS heading, so no sensor or calibration is needed), gear, speed and input bars. HISTORY: 30-second traces of RPM, boost and throttle. |

Start-up behaviour (auto / always dash / phone layout) is in the head-unit
dash's SETTINGS → Units & log.

## Screenshots

All from the built-in demo car.

| Phone dashboard | Track | Head-unit dash | GT3 race dash |
| --- | --- | --- | --- |
| ![Dashboard](test/goldens/1_dashboard.png) | ![Track](test/goldens/2_track.png) | ![Head-unit dash](test/goldens/hu_1_live.png) | ![GT3 race dash](test/goldens/gt3_1_track.png) |

Regenerate them with `SCREENSHOTS=1 flutter test --update-goldens`.

## Run it

```bash
export PATH=$HOME/development/flutter/bin:$PATH
flutter pub get
flutter test                 # unit + UI smoke tests
flutter run                  # with an Android phone plugged in (USB debugging on)
flutter build apk --release --split-per-abi
```

Most phones want `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`.
Release builds are currently signed with the debug key, which is fine for
your own phone. Set up a real signing key before you distribute the app.

## Testing without a car

1. **Demo car (in the app):** Connect → Start demo. A simulated 2.0 L petrol
   car laps a 2 km circuit (about 56 s a lap) with matching GPS, so laps get timed. It has
   stored, pending and permanent codes to read and clear.
2. **Laptop simulator over Wi-Fi:** `python3 tool/elm327_sim.py` (no
   dependencies). In the app: Connect → Wi-Fi → your computer's LAN IP,
   port 35000. Add `-v` to see every command, or `--drop-prompt-every 7` /
   `--no-data-every 5` to test how the app copes with a flaky adapter.
3. **Automated:** `SIM_PORT=35099 flutter test test/sim_wifi_test.dart`, with
   the simulator started on that port, runs a full session over a real socket.

## Hardware

Any ELM327-compatible **Bluetooth LE** or **Wi-Fi** adapter. Better-made ones
(OBDLink CX, Vgate iCar Pro BLE) answer faster and more reliably than "v1.5"
clones, and that matters for lap logging. Classic Bluetooth adapters (the
kind that pair with PIN 1234) are not supported yet; see "Next steps".

## How it works

```
UI (lib/ui)  ──  AppController (lib/app)  ── GpsService / LapTimer / Recorder
                        │
                  ObdSession   connect sequence, PID discovery, polling, DTCs
                        │
                  Elm327       one command at a time, '>' framing, timeouts, resync
                        │
                  Transport    BLE (universal_ble) │ Wi-Fi (TCP) │ Demo (emulated ELM327)
```

- **Connect sequence:** `ATZ ATE0 ATL0 ATS0 ATH1 ATAT1 ATSP0`. Then `0100`
  makes the adapter find the bus protocol and proves the car is answering,
  and `ATDPN`/`ATDP` read the protocol. Next come the support masks
  (`0100`…`01C0`, following each mask's "more" bit) and the VIN (`0902`).
- **Headers on** (`ATH1`), so every reply says which module sent it. The
  parser in `lib/obd/frames.dart` handles 11/29-bit CAN, ISO-TP multi-frame,
  legacy K-line/J1850 and headerless replies.
- **Fast polling:** on 11-bit CAN the engine is addressed directly
  (`ATSH7E0`). Up to 4 PIDs go in one request, and the expected frame count
  is appended so the adapter can stop waiting early. Both features fall back
  automatically if the adapter or car does not cope. Fast PIDs (RPM, speed,
  throttle…) are read every cycle; slow ones (temperatures, fuel level)
  take turns.
- **Fuel:** the ECU's own fuel rate (PID 5E) if reported. Otherwise
  MAF ÷ (14.7 × commanded lambda). Otherwise speed-density from MAP/IAT/RPM,
  but only if you set the engine displacement in Settings. These are
  estimates and are labelled as such.
- **Reconnect:** if a real adapter drops, the app retries 3 times. A
  recording keeps going, with OBD columns left blank while the link is down.

## Next steps

- Classic Bluetooth (SPP) adapters: needs a small Kotlin platform channel
  for RFCOMM.
- Background recording with the screen off: needs an Android foreground
  service for location.
- Manufacturer-specific PIDs for your car (Mode 22), once you know the make
  and model.
- More dash pages from the design set (Tuner MFD, Performance MFD).
- Transmission temperature on the Premium MFD (needs a make-specific PID).
- Swap the stand-in fonts for the designs' Barlow / JetBrains Mono / Oxanium / Saira.

## Credits

Bundled fonts, each with its licence in `assets/fonts/`:
Roboto and Roboto Condensed (Apache 2.0) and JetBrains Mono Nerd Font (SIL OFL 1.1).
