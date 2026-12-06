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
| GT3 race | Shift lights, a big gear (see **Gear** below), lap time / last / best, live delta to best, and fuel laps. Long-press the gear to show the speed (or any reading) there instead; the gear then moves to the number under it. Its SET panel has TRACK/STREET presets, shift point, tank size and start/finish line controls. |
| Premium MFD | ENGINE: dials with peak (MAX) values and RESET, plus three readouts. DRIVING: G-force plot (worked out from speed changes and GPS heading, so no sensor or calibration is needed), gear, speed and input bars. HISTORY: 30-second traces. |
| Analog pods | Six half-circle gauges (boost, battery, oil temp, RPM ×1000 with TPS, AFR, water temp) with colour zones, a filled value sweep and segmented digits. Long-press a pod to change it, or its bottom edge for the small readout. |
| Street spec | Three race displays tuned for the road, in one theme: **swipe** between a rising bar-graph tach with four vertical bars, a segmented ring tach, and a round arc tach. Each has a big gear, speed, and side readouts; BAR and ARC add fuel, throttle and battery along the bottom. The tach scale, amber and red zones and shift flash follow the shift point in Settings. Long-press any readout to change it, including the gear: pick the speed for it and the gear moves to the readout underneath (each display keeps its own choices). The tach stays fixed. Tap for MENU. |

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

## Android Auto

Apex OBD can draw its dash live on your car's Android Auto screen, using the
theme you picked. It is the same session as the phone: the same adapter
connection, recording and lap timer. If the phone app isn't running, opening
Apex OBD on the car starts it and reconnects to your last adapter.

| Classic | GT3 race | Premium MFD | Street spec: RING |
| --- | --- | --- | --- |
| ![Classic on Android Auto](test/goldens/car_1_classic.png) | ![GT3 race on Android Auto](test/goldens/car_2_gt3.png) | ![Premium MFD on Android Auto](test/goldens/car_3_premium.png) | ![Street spec on Android Auto](test/goldens/car_4_street.png) |

On the car you get the dash and two buttons. Nothing on the dash itself
can be tapped:

- **Theme** steps through the themes.
- **Display** switches Street spec between BAR, RING and ARC, and Premium MFD
  between ENGINE, DRIVING and HISTORY. It only shows on those two themes.

Gauge choices, units, the shift point and so on come from the phone app.

**Setup (one time).** Android Auto has no category for gauge apps, so Apex
OBD shows up as a navigation app, which is the only kind allowed to draw its
own screen. This means it can't go on the Play Store, and Android Auto only
lists it once you allow unknown sources:

1. Install the APK and open Apex OBD on the phone once. Allow Bluetooth and
   location there, because the car screen can't ask for permissions.
2. On the phone, open Android Auto's settings (Settings → Connected devices →
   Connection preferences → Android Auto, or search Settings for "Android
   Auto").
3. Scroll to the bottom and tap **Version** about 10 times, until it asks to
   allow development settings. Say OK.
4. Open the ⋮ menu at the top right → **Developer settings** → turn on
   **Unknown sources**.
5. Connect to the car. Apex OBD is in the car's app launcher. If it's
   missing, check **Customise launcher** in Android Auto's settings.

**One screen at a time.** The phone and the car share one dash, so only one
of them shows it. While Apex OBD is open on the phone, the phone has the
dash and the car screen says "Open on your phone". Switch to another app or
lock the phone, and the car gets the dash back within about half a second.

To try it without a car, use Google's Desktop Head Unit (DHU) from the Android
SDK (SDK Manager → SDK Tools → Android Auto Desktop Head Unit Emulator). Pick
**Start head unit server** from the ⋮ menu in Android Auto's settings, run
`adb forward tcp:5277 tcp:5277`, then start `desktop-head-unit` from
`$ANDROID_HOME/extras/google/auto/`.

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
- **Smooth gauges:** a cheap adapter manages about 10 readings a second, so
  a needle that jumped to each one would move at 10 fps. Instead, needles,
  bars, arcs, shift lights and the G-force dot glide from one reading to the
  next over the time between them (`lib/obd/glide.dart`), and the dash is
  redrawn on every frame while anything is moving. That's capped at 60 fps
  even on 90 and 120 Hz screens (`lib/ui/dash_frames.dart`). Once everything
  has arrived, the dash stops drawing frames until the next reading. Numbers
  and warnings always use the real reading, not a value in between.
- **Fuel:** the ECU's own fuel rate (PID 5E) if reported. Otherwise
  MAF ÷ (14.7 × commanded lambda). Otherwise speed-density from MAP/IAT/RPM,
  but only if you set the engine displacement in Settings. These are
  estimates and are labelled as such.
- **Gear:** on connect the app asks every module whether it reports the
  gear itself (standard PID A4, usually from the transmission module). Few
  cars do, but where one does the dash shows the car's own gear, with N for
  neutral. Otherwise the gear is learned from the RPM/speed ratio and saved
  per car: reliable on manuals and dual-clutch gearboxes, patchy on
  automatics (torque converter slip), and mostly "–" on CVTs. Standard OBD
  can't show P, R or D. On cars with no usable gear, long-press the big gear
  on GT3 or Street spec and pick the speed.
- **Reconnect:** if a real adapter drops, the app retries 3 times. A
  recording keeps going, with OBD columns left blank while the link is down.
- **Android Auto:** one Flutter engine (`ApexEngine.kt`) runs the app for
  both screens. The car screen is a Car App Library navigation screen
  (`car/ApexCarAppService.kt`). Its drawing surface gets the engine's frames
  whenever the phone screen is closed (`CarDisplay.kt`), and Dart switches to
  a dash with nothing to tap (`lib/ui/car_view.dart`). The car's buttons
  reach Dart over the `apex/car` channel (`lib/car/car_bridge.dart`).

## Next steps

- Classic Bluetooth (SPP) adapters: needs a small Kotlin platform channel
  for RFCOMM.
- Background recording with the screen off: needs an Android foreground
  service for location.
- The gear and selector position (P/R/N/D) from the transmission's own
  manufacturer readings, for automatics that don't report PID A4.
- Manufacturer-specific PIDs for your car (Mode 22), once you know the make
  and model.
- More themes from the design set (Tuner MFD, Performance MFD).
- Apple CarPlay: needs an iOS build (on a Mac), the Apple Developer Program
  and a CarPlay entitlement from Apple. Apple only lets real navigation apps
  draw their own screen, so on CarPlay the readouts would likely sit in
  Apple's templates rather than the drawn dash.
- Transmission temperature on the Premium MFD (needs a make-specific PID).
- Swap the stand-in fonts for the designs' Barlow / JetBrains Mono / Oxanium / Saira.

## Credits

Bundled fonts, each with its licence in `assets/fonts/`:
Roboto and Roboto Condensed (Apache 2.0) and JetBrains Mono Nerd Font (SIL OFL 1.1).
