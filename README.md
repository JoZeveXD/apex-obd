# Apex OBD

An Android OBD2 app (Flutter) for an ELM327-compatible adapter: live gauges,
fault codes, GPS lap timer, and trip/track logging. A built-in demo car makes
every feature usable without an adapter.

## How it is laid out

The app runs in landscape on every device (phone, tablet or Android head
unit) and opens straight into a full-screen dash. Everything is drawn in the
style of the original head-unit mockup.

- **Dash:** the gauge theme you picked. **Long-press any gauge** to choose
  what it shows: any of the 40 standard PIDs or 4 calculated values. Only data
  on screen is polled, so fewer gauges means a faster refresh. Your choices
  are saved.
- **THEMES:** live previews of every gauge theme. Tap one to use it.
- **MENU:** big tiles for everything else, each with a live status line.

| Theme | What it shows |
| --- | --- |
| Classic | The original mockup: RPM arc, big speed, coolant and oil, and up to 12 tiles. Tiles turn amber or red at warning/danger thresholds, and a banner names the worst one. If the link drops, the last values stay on screen dimmed. |
| GT3 race | Shift lights, gear (learned from RPM/speed and remembered per car), lap time / last / best, live delta to best, and fuel laps. Its SET panel has TRACK/STREET presets, shift point, tank size and start/finish line controls. |
| Premium MFD | ENGINE: dials with peak (MAX) values and RESET, plus three readouts. DRIVING: G-force plot (worked out from speed changes and GPS heading, so no sensor or calibration is needed), gear, speed and input bars. HISTORY: 30-second traces. |
| Analog pods | Six half-circle gauges (boost, battery, oil temp, RPM ×1000 with TPS, AFR, water temp) with colour zones, a filled value sweep and segmented digits. Long-press a pod to change it, or its bottom edge for the small readout. |
| Street spec | Three race displays tuned for the road, in one theme: **swipe** between a rising bar-graph tach with four vertical bars, a segmented ring tach, and a round arc tach. Each has a big gear (N when stopped), speed, and side readouts; BAR and ARC add fuel, throttle and battery along the bottom. The tach scale, amber and red zones and shift flash follow the shift point in Settings. Long-press any readout or the speed to change it (each display keeps its own choices); the tach and gear stay fixed. Tap for MENU. |

| Menu page | What it does |
| --- | --- |
| Track | GPS lap timer against a start/finish line you mark while driving. Crossing times are interpolated between GPS fixes. Shows the live delta to your best lap, last/best lap, a live map and a lap list. Works with GPS alone, no adapter needed. |
| Fault codes | Reads stored, pending and permanent codes from every module, with descriptions. Also shows the freeze frame, check-engine light state and emissions readiness monitors. Clearing codes asks for confirmation first. |
| Logs | Each recording is a CSV (5 rows/s: GPS + engine data) plus a summary: distance, time, average/top speed, fuel used, economy, max RPM/coolant, and laps. Share the CSV from the detail page. |
| Adapter | Demo car, Wi-Fi or Bluetooth LE adapters, the connect steps, and what the car reported (protocol, VIN, modules, supported PIDs). |
| Settings | Units, recording, the classic dash's tiles, engine size, tank, shift point, minimum lap time, saved lines, and the adapter traffic log. |

Start or stop a recording from the menu (START REC), or from the Track and Logs pages.

## Screenshots

All from the built-in demo car.

| Classic dash | Themes | Menu | Change a gauge |
| --- | --- | --- | --- |
| ![Classic dash](test/goldens/classic_1_live.png) | ![Themes](test/goldens/classic_5_themes.png) | ![Menu](test/goldens/classic_6_menu.png) | ![Gauge picker](test/goldens/classic_3_picker.png) |

| GT3 race | Premium MFD | Analog pods | Fault codes (phone) |
| --- | --- | --- | --- |
| ![GT3 race dash](test/goldens/gt3_1_track.png) | ![Premium MFD](test/goldens/pm_1_engine.png) | ![Analog pods](test/goldens/pods_1_live.png) | ![Fault codes](test/goldens/phone_4_codes.png) |

| Street spec: BAR | Street spec: RING | Street spec: ARC | Street spec (phone) |
| --- | --- | --- | --- |
| ![Street spec bar-graph tach](test/goldens/street_1_bar.png) | ![Street spec ring tach](test/goldens/street_2_ring.png) | ![Street spec arc tach](test/goldens/street_3_arc.png) | ![Street spec on a phone](test/goldens/phone_8_street.png) |

Regenerate them with `SCREENSHOTS=1 flutter test --update-goldens`.

## Run it

```bash
export PATH=$HOME/development/flutter/bin:$PATH
flutter pub get
flutter test                 # unit + UI tests
flutter run                  # with an Android phone plugged in (USB debugging on)
flutter build apk --release --split-per-abi
```

Most phones want `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`.
Release builds are currently signed with the debug key, which is fine for
your own phone. Set up a real signing key before you distribute the app.

## Testing without a car

1. **Demo car (in the app):** MENU → ADAPTER → Demo car. A simulated 2.0 L petrol
   car laps a 2 km circuit (about 56 s a lap) with matching GPS, so laps get timed. It has
   stored, pending and permanent codes to read and clear.
2. **Laptop simulator over Wi-Fi:** `python3 tool/elm327_sim.py` (no
   dependencies). In the app: MENU → ADAPTER → Wi-Fi adapter → EDIT, then enter
   your computer's LAN IP and port 35000. Add `-v` to see every command, or `--drop-prompt-every 7` /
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
- More themes from the design set (Tuner MFD, Performance MFD).
- Transmission temperature on the Premium MFD (needs a make-specific PID).
- Swap the stand-in fonts for the designs' Barlow / JetBrains Mono / Oxanium / Saira.

## Credits

Bundled fonts, each with its licence in `assets/fonts/`:
Roboto and Roboto Condensed (Apache 2.0) and JetBrains Mono Nerd Font (SIL OFL 1.1).
