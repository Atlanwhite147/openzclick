# Changelog

All notable changes to this project are documented here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project adheres to [Semantic Versioning](https://semver.org/).

## [0.3.0] - 2026-10-30

### Added
- Settings survive a restart: gear profile, current gear, tap positions and whether the publishers were running.
- Gear profile selector in the trainer screen, swapping the transmission without losing the position in the block.
- Entitlement template and procedure for multicast on iOS (`docs/ios-multicast.md`).

### Changed
- The trainer screen is more compact, so every control fits on a phone screen.

## [Unreleased]

### Added
- **The screen names the one case nobody could explain: MyWhoosh looked
  before the bridge was there.** It browses for `_openbikecontrol._tcp` once,
  at startup, and never again. The bridge now reads the mDNS traffic it already
  answers, remembers when a browse arrived and when its own announcement began,
  and when every browse came first it says so in the simple screen, with the
  one action that helps: quit MyWhoosh and open it again. The measurement is a
  wire observation; attributing the browse to the game is an inference, and the
  card only appears when a browse was actually seen.
- **The bridge can now be the Bluetooth controller an application connects to.**
  The GATT service uses the specification's UUIDs (`d273f680`, buttons `f681`,
  haptics `f682`, app info `f683`) instead of project-local ones, with the SIG
  Device Information service beside it. Notifications go through one serialized
  queue spaced by 500 ms, because Android drops concurrent notifications and a
  lost release leaves a button stuck down; buttons changed together share one
  frame, capped at the specification's 20 bytes. The Android backend
  (`BluetoothGattServer`) is written and compiles; macOS and iOS still need a
  `CBPeripheralManager` one, and nothing has been measured against a real
  application yet.
- **An iOS announcement that does not need Apple's entitlement.** The system
  Bonjour publisher registers `_openbikecontrol._tcp` on the port the bridge
  already holds; the daemon emits the multicast. `NWListener` was not used
  because it must own the port, and this one is already open in Dart. What
  remains unproven is whether a game on another device connects to an iPhone
  that announces: nothing has been measured on an iPhone.
- **The application says when a newer release exists, and nothing more.** Once a
  day, after the first frame, one GET of the static `downloads/version.txt` with
  a three second timeout; the published version is compared by number, so 0.3.10
  is newer than 0.3.9 and a build number breaks a tie. A newer release puts one
  line on the simple screen and a `Check now` card in Advanced. A failed check is
  silence: no error, nothing stored, nothing retried before the next launch.
  Nothing is downloaded or installed, and the request carries no identifier.
- **A menu bar item on macOS, and keyboard injection with `CGEvent`.** The
  application keeps running when its window closes, shows the bridge state in the
  menu bar and starts or stops it from there. Keys and clicks are posted as
  `CGEvent`s once the rider grants the Accessibility permission, which the first
  press asks for. The macOS build is no longer sandboxed, because a sandboxed
  application cannot be granted that permission. Unit-tested against a mocked
  channel; not measured on a Mac.

### Changed
- **The interface says an iPhone is not supported, in the same breath as it runs
  the bridge.** The announcement now works on iOS, but no game on another device
  has been measured connecting to an iPhone: the Network screen therefore keeps
  the publish switch and carries one sentence saying the platform is not
  supported yet, so that a running bridge is never read as a promise.
- Documentation no longer lists iOS as a supported platform. Supported platforms
  are Windows, macOS and Android: no iPhone has been tried with a real
  controller, so nothing of that chain is measured. The announcement itself is no
  longer the blocker, the system publisher provides it without an entitlement;
  what is unproven is a game on another device connecting to a phone. An iPhone
  stays useful as a console. The iOS build keeps compiling and its unsigned
  `.ipa` stays on the release page, labelled as unsupported.

### Fixed
- **The release page no longer offers a file nothing builds.** All four
  publishing workflows still described `app.swbn` and `update_manifest.json`
  among the release assets, but the browser target was removed and no workflow
  produces them any more: the body promised a download that cannot exist. The
  two lines are gone from each `body`.
- **The version stamped in a bug report matches the build.** `appVersion` in
  `app/lib/platform/version.dart` still said `0.3.3+6` while `pubspec.yaml` had
  moved to `0.3.4+7`, so `version_test.dart` failed and a report from this build
  would have sent a maintainer to the wrong commit.
- **Buttons no longer vanish on a session that holds keys.** A controller that
  answered the encrypted handshake with `RideOn` and then streamed its frames in
  clear had every press silently dropped: the decryption failed, the frame was
  discarded with no trace, and `Last buttons` stayed `none` on a link that
  reported itself ready. Frames are now read as ciphertext first, then as plain
  frames, and the link log says so once per link ("clear frames on a session
  with keys: read as plain").
- **A failed connection now says why.** The `catch` of `connect()` writes
  `connect failed: <exception>` in the link log before turning the error into a
  rider-facing sentence; the macOS capture of 2026-11-26 showed a session
  cancelled 20 s after it came up with not one GATT write, and nothing in the
  log said which step threw.
- **Two discovery passes instead of three,** and the pass that actually found
  the controller is recorded: the same capture showed four characteristic reads
  per connection, three of them from a full discovery whose result was thrown
  away.
- **The session opens with the plain exchange, immediately.** `RideOn 02 03`,
  `00 08 00`, `00 08 10` at 100 ms, then `FF 04 00`, then `RideOn` every three
  seconds. The encrypted request is no longer written first and the opening no
  longer waits for a key echo or a three-second fallback: with zero GATT writes
  in the macOS capture, that wait was the whole bug. Keys are still derived, so a
  firmware that answers in ciphertext is still read.
- **A write that goes nowhere is no longer reported as sent.** A null command
  characteristic used to make `await null` succeed; it is now an explicit
  refusal. Frames are recorded after they went out, not before, and the write is
  sent without response when the characteristic only accepts that (`00000003`).
- **A refused activation frame no longer abandons the opening:** it is logged and
  the sequence continues.
- The CI format check named the two files that had drifted
  (`bluetooth_warm_up.dart`, `controller_scan_failure_test.dart`); both are
  formatted.

### Added
- **A Windows installer, and a build that proves it installs.** Unzipping an
  archive into a folder the rider has to remember is not how anyone installs a
  program. `installer/openzclick.iss` produces `openzclick-setup.exe`: per user,
  so no administrator prompt, with a Start-menu entry, an optional desktop
  shortcut, an optional autostart value under `HKCU`, and an uninstaller that
  removes all of it. The payload is compressed as one solid block, so nothing
  inside can be inspected from outside; the Windows workflow therefore runs the
  installer silently on the runner, checks the executable, its size, the Flutter
  engine and the registered uninstaller, then uninstalls and checks the directory
  is empty. `installer/openzclick.iss`, `.github/workflows/windows.yml`.
- **The interface is one file per screen.** `app/lib/main.dart` held the root, the
  navigation shell, four screens and two console cards in 1212 lines. It holds 64
  now: the shell in `ui/shell.dart`, one file per section under `ui/screens/`, the
  console cards in `ui/console_cards.dart`, and `docs/ARCHITECTURE.md` carries the
  layout with the reason for it.
- **The lamp is also the way to the fix.** `Not ready` was a verdict with no exit:
  the rider was told something was wrong and left to find the tab. Unlit, the lamp
  is a button — Network when the bridge is stopped, Gears when the chain is
  unanswered — with a tooltip saying which. Lit, it is a plain lamp again.
- **An entry-point test.** Splitting `main.dart` dropped `void main()`: `flutter
  analyze` was clean and the whole suite passed while every release build was
  dead, and Windows reported it as a CMake custom build exiting with code 1,
  naming no cause. `test/entry_point_test.dart` imports the library and asserts
  that `main` exists, so the suite fails on that split.
- **The report now says what the link itself did.** Frames say what the
  controller said; they cannot say whether the subscription to `0002` was ever
  accepted, when the plain session opened, or how long the link lived. Measured
  need: the Windows build lost its controller at **~57 s** on 2026-11-12 and the
  report could only offer `discoverServices | device is not connected`, which is
  the same line a refused subscription and a closed link both produce. A
  `link (N, oldest first)` section now carries the sequence — connected, services
  discovered, `notify on 0002: accepted|refused`, opening the plain session,
  link ended after N s, reconnect attempts and their refusals — kept across
  reconnections, because the failure worth reading is a drop followed by what the
  next attempt did. The GATT tree is also rebuilt after the subscriptions, so its
  `notifying` flag states what is actually notifying instead of what was
  advertised before them. `app/lib/ble/device_report.dart`,
  `app/lib/ble/controller_connection.dart`.
- **The pairing list and the report name which pod is in hand.** Both pods of a
  pair announce themselves as `Zwift Click`, and the difference is not cosmetic:
  only the left one is locked to Zwift, so a rider told "use the right pod" had no
  way to check which one the application had found. The advertising data carries
  the answer — manufacturer `0x094A`, first byte `0x0A` for the right pod and
  `0x0B` for the left — and an unknown code stays unnamed rather than guessed.
  `core/lib/src/protocol/controller_side.dart`, `app/lib/main.dart`,
  `app/lib/ble/device_report.dart`.

### Fixed
- **The CI stops following the Flutter channel.** Every workflow asked for
  `channel: stable`, so the toolchain changed under a green build: on 2026-11-12
  stable moved to 3.50.0, which deprecates `package:flutter/material.dart` in
  favour of `material_ui`, and the four build workflows plus the CI job failed on
  `flutter analyze` — 14 findings reported as errors — while the same commands
  passed on 3.47.9 locally. The version is now pinned to 3.47.9 in all five
  workflows, and `CONTRIBUTING.md` says how to move it: bump the pin and migrate
  the imports in the same commit.
- **The browser's report no longer blames the controller.** A page only ever
  receives the GATT services it named when it opened the link, so a missing
  `0x180a` there means "this page did not ask", not "this controller has no
  Device Information service". Measured on the right pod on 2026-11-12: the same
  controller answered all five `180a` strings over Windows and showed
  `none: the controller exposes no 0x180a service` in Chrome. The report now
  words the absence after the host that looked. `app/lib/ble/device_report.dart`,
  `app/test/device_report_test.dart`.
- **The link now survives past a minute on a Click v2, verified on hardware.**
  Three frames were missing, and each one was found in
  [`clickbridge`](https://github.com/jasasonc/clickbridge), which rides on this
  firmware with no Zwift application installed. `FF 04 00`, 300 ms after the
  opening `RideOn 02 03`: the opening is not finished at the marker, and without
  this frame the pod holds 57 to 62 s and then stops, whether the host writes a
  bare `RideOn` every three seconds or the activation frame `00 08 00` — both
  were measured and neither held it. Then `0x18`, a reset, which is the only way
  back into a pod that has closed its session: such a pod is asleep and refuses
  every connection. It announces that state itself, on the reply channel, with
  `FF 05 00 EA 05` or `... FA 05`, and the reset is now also written on a
  **periodic** cadence every 50 s while the link still answers — the mode that
  works here, where the announcement never arrives before the drop. Measured on
  the right pod on 2026-11-12: three complete cycles, the pod rebooting,
  re-advertising and the session reopening in about two seconds, `Connected`
  after five minutes, and a rider shifting in MyWhoosh without touching the pod.
- **A write can no longer wedge the supervision.** A WinRT write to a pod that has
  gone away can hang for ever, and that loop carries the whole link: measured, a
  session that stopped being written at +23 s while the screen still read
  "connected". Each write now has a five-second ceiling, and a line every ten
  seconds records the age of the link, the number of arming frames written and
  whether a restart is in flight, so a report can tell a loop that stopped from a
  controller that died.
- **Two quick presses are two gear changes.** Reported from MyWhoosh: going down
  several gears needed a pause between presses. The detector defaulted to the
  deferred mode with a 320 ms window, and the second press inside that window was
  spent on the double-tap action — steering — so it never reached the gears,
  while the first press waited a third of a second before acting. The immediate
  mode is now the default, and no button spends its double tap on steering unless
  the rider binds it; a button without a double-tap action treats a second press
  as what it looks like, the next gear. `core/lib/src/mapping/button_gestures.dart`.

### Changed
- **The browser asks for the battery and the Device Information service.** A page
  is granted only the services it names when it pairs, so the web build named the
  vendor service alone and could never show a battery level or a firmware
  revision: measured on the right pod on 2026-11-12, where the same controller
  answered all five `180a` strings and the battery service under Windows. The
  requested list now lives in `ControllerUuids.requested`, vendor service first,
  and `app/lib/ble/controller_connection.dart` asks for it on the web.
- **The link is no longer given up after one refusal.** A Click v2 sleeps, drops
  about a minute and a half into a session when its Zwift encryption context has
  lapsed, and refuses the first reconnection that follows. The bridge used to try
  exactly once, then sit on `failed` until the rider pressed *Scan* and *Connect*
  again, which is a controller lost mid-ride. It now retries every three seconds
  until the link is back, rescans when the address stops answering, and stops only
  when the rider presses *Disconnect*. The cadence is the one
  `pizero_bikecomputer` uses against the same pod.
- **The plain session opens in the controller's own words.** The opening frame was
  a bare `RideOn`; it is now `RideOn 02 03`, which is exactly what this unit
  answers when it grants a plain session (`52 69 64 65 4F 6E 02 03 C8 00 …`) and
  what `zwiftboard` sends. The two activation frames follow as before.
- **A drop inside two minutes is explained, not just reported.** The controllers
  screen now names the cause — the Click v2 encryption context that Zwift
  refreshes about once a day — and the two remedies, instead of showing `failed`
  and nothing else.
- **The keepalive story is corrected by measurement.** `docs/controllers.md`
  claimed a three-second `RideOn` holds a Click v2 for a whole ride. Measured on
  hardware: the pod echoed every write and still dropped 92 seconds after the link
  came up. The section now records the measurement, the 24-hour rule and its
  source.
- **The device report collapses a run of identical frames.** A Click v2 streams
  its resting mask about ten times a second, so the forty slots of the ring held
  four seconds of a ride: a rider pressed five buttons and copied a report that
  showed none of them. A frame identical to the one before it now takes no new
  slot and increments a count instead, drawn as `23 08 ff ff ff ff 0f  x31`, so
  the same forty entries cover minutes and still show every change of state.
- The `Z` row of the button table was wrong: `23 08 7f ff ff ff 0f` ends its
  varint on the first byte and clears bits 7 to 31. The frame a pod actually sends
  for `Z` is `23 08 ff fe ff ff 0f`, measured on firmware 1.1.0.
- **The button frame is kept whole.** The `23 08 <varint>` notification was
  projected onto two booleans, `up` and `down`, the moment it was decoded: every
  other position the controller reports was thrown away before anything could see
  it, which is why the left pod's arrows could not even be looked for. The frame
  is now a `ClickButtonMask` — a bitfield of the pressed positions, with the
  wire's inverted convention (a press **clears** the bit) flipped once at the
  decoder so no rule downstream has to remember it — and `ClickMessage` carries
  it. `ClickButtons` is gone; the gear engine reads the same two bits through
  `up` and `down`, so nothing a rider does has changed. A position that was never
  measured is named `bit 17` rather than given a plausible name, and the left
  pod's arrows stay unnamed until the device report says what they are.
- **A frame repeated by the second pod is not a second press.** The two pods of a
  pair mirror each other's state, and an action fired on the state rather than on
  its change counts one press twice. The mask makes the difference explicit
  (`newlyPressedSince`, `releasedSince`), and a test decodes the same frame twice
  and asserts one gear moved, not two: `core/test/mapping/button_gestures_test.dart`.
  `core/lib/src/protocol/controller_protocol.dart`, `core/test/protocol/button_mask_test.dart`,
  `docs/controllers.md` and `docs/INTEGRATION-PLAN.md` follow.
- **`docs/controllers.md` carries the frames this bridge was missing**: the
  opening, the arming frame that follows it, the reset, and why a pod that has
  closed its session refuses every connection until it is restarted.

### Fixed
- **The multiplier moves the gear everywhere, not only in the typed keys.** Set to three, one press sent three keys to the application while the interface's own gear moved by one — measured on the machine, gear 8 to 9 with the application three gears ahead. The count now drives the ladder, the network publication and the typed keys from one place, so the screen cannot disagree with what the application received. `app/lib/state/app_state.dart`, `app/lib/net/injection_publisher.dart`.

### Added
- **A battery warning that fires once, not once per frame.** The pod reports its level repeatedly; a threshold tested on every frame produces a banner nobody can read. `BatteryWatch` announces one notice per crossing, escalates from low to critical, needs the level to climb clear before it clears (so 19, 21, 19, 21 is one battery), treats `0xFF` as "no news" rather than "recovered", and forgets everything when the pod disconnects. The controllers screen shows the sentence. `core/lib/src/protocol/battery_watch.dart`.
- **One place that decides whether a link should exist.** `LinkPolicy` answers a question the watchdog does not: release the pod when nothing has wanted it for ten minutes, reconnect only on a failed write, never cut a rider mid-ride for a battery level. Pure logic with every rule tested; **not wired to a timer yet**, because the delays need one measured session to be honest rather than invented. `core/lib/src/protocol/link_policy.dart`.
- **The keys are editable, per application.** The shipped table covers three applications; a rider on a fourth had no way to say which key their application expects. *Adjust the keys* on the Network tab edits the table in place, remembers the change per application, and an empty field restores the shipped binding. `app/lib/net/key_profiles.dart`, `app/lib/state/app_state.dart`.
- **Gestures beyond a tap.** `ButtonGestureDetector` now knows a long press, and a second mode that acts on the press instead of waiting for the double-tap window — the wait costs a third of a second on every gear change, which is the gesture a rider repeats most. The deferred mode stays the default because a direction choice at an intersection must not also change the gear; the fast mode is there for a setup that binds no double tap. A hold cancels the tap it replaces, and a button without a long-press action behaves exactly as before. `core/lib/src/mapping/button_gestures.dart`.
- **The keys belong to the application, not to one table.** `i` and `k` are MyWhoosh, `,` and `.` are Rouvy, `W` and `S` are Biketerra, and a single global map made two of those three wrong. The Network tab now picks the application, and each shipped profile names the page its bindings were read from, because the public shortcut lists disagree — the direction of `i` and `k` in MyWhoosh is settled by two independent implementations, not by a table. A multiplier sends one, two or three keys per press for applications that expose a ladder rather than a gear ratio. `app/lib/net/key_profiles.dart`, `docs/injection.md`.
- **Keys go to the window the rider means.** A synthetic keystroke lands in whatever window owns the focus, and clicking this application to press a shift hands the focus to it, which is why the phone console existed at all. The Network tab now takes a fragment of the training application's window title: when it is set, every keypress restores and raises that window first, and a missing window means the key is **not** sent rather than typed blind (`app/lib/net/window_focus.dart`, `windows_focus.dart`). Windows only, title only, and a `SetForegroundWindow` Windows refuses is reported instead of ignored. The idea is `zwiftboard`'s (MIT).
- **Wheel size instead of resistance percentage.** A trainer works out its brake force from the distance one pedal stroke covers, so the bridge now sends one wheel size per gear and leaves the terrain exactly as the riding application sent it. This removes the `trainerMaxWatts` calibration, which was a property of the machine and of the speed, and stops the bridge fighting the grade the application imposes. `core/lib/src/shifting/parked_gear.dart` holds the arithmetic, `transports/lib/src/trainer/wahoo_wheel_circumference.dart` the frame (command `0x48`, tenths of a millimetre, little endian).
- **The parked gear, asked once.** What the rider feels is the gear ratio of the bike's chain times the wheel size the trainer works from, and the bridge only controls the second half. The Gears screen now asks where the chain sits and stores the answer, because a ladder built on a wrong assumption is 89 % too hard from a 50/11 parking spot with no symptom beyond tired legs: the step sizes stay right and only the whole ladder moves. A *Quietest* button picks the lowest ratio that still keeps every gear reachable, which is also what keeps the flywheel slow and the room silent.
- **Cycling Power (0x1818)**, so applications that look for a plain power meter instead of an FTMS trainer show watts and cadence rather than `0 W` and `0 rpm`. Power and crank revolution counters come from one clock, with the fraction of a revolution carried between frames and the 16-bit counters wrapping as the specification allows.
- A trainer command is applied one gear at a time, with the acknowledgement awaited between two frames. A KICKR takes 59 to 238 ms to acknowledge (138 ms on average), so a second shift in flight used to lose one of the two frames and leave the rider in a gear the screen did not show. A gear asked for while another is being applied is dropped rather than queued.
- The start screen says where the downloadable application comes from, with the address shown and copyable, instead of asking a novice to "install openzclick" without saying that a file exists.
- **A device report, copied in one tap.** No machine used to write this project has a Bluetooth radio, so every rule runs against a fake controller, and the gap can only be closed from the other side. *Controllers*, then *Copy device report*, yields the application version (checked against `pubspec.yaml` by a test), the host, the device name and identifier, the five strings of the Device Information service, the whole GATT tree with its properties, and the last 40 frames with their direction and timing relative to the moment the link was made. Frames are recorded **before** they are parsed, so a frame the decoder does not recognise is still in the report — that is usually the finding. Identifiers are reduced to canonical form because WinRT reports a vendor service as `fc82` where Android returns the 128-bit form. `app/lib/ble/device_report.dart`.
- **Windows keyboard and pointer injection** through `SendInput`, so the platform where most riders are gets the same synthetic input Linux already had. The four traps are handled and named in the code: `cbSize` is `sizeof(INPUT)` (40 bytes) and not `sizeof(KEYBDINPUT)` (24); a press and a release are two separate calls 12 ms apart; `SendInput` returns how many events it inserted and **zero is a failure**, because UIPI refuses to inject into a window of higher integrity and `GetLastError` does not name that; and a key name the table does not know is refused rather than guessed. The buffer layout and the key table live in plain Dart, tested without Windows. `app/lib/net/windows_injection.dart`, `docs/injection.md`.
- **The Windows injector, measured on a real machine.** It had only ever run against a buffer in plain Dart, because no machine used to write the project had a radio or a Windows desktop. A PC with Windows 11 was driven from another computer: a console connected over the network to the bridge, `shiftUp` and `shiftDown` were typed there, the gear went `10 → 11 → 10`, and a window that did **not** own the application received `i` then `k`. That is the unknown the project could not close alone: `SendInput` reaches a normal window from a process that does not have the focus. It does not establish that MyWhoosh, Zwift or Rouvy *accept* injected events, which is a different question and stays open in `docs/ROADMAP.md`; `docs/injection.md` records the protocol, the result and the one caveat worth keeping — the application ran with administrator rights, so the everyday case of both sides at normal integrity is still unmeasured.

### Fixed
- **The link is held by a write, not by the buttons.** The supervision reconnected after 45 seconds without a button frame. That is wrong twice over: coasting for a minute is normal riding, and a pod keeps its session from the host side. A Click v2 drops about 65 seconds after the **last write** it received — measured by [`zwiftboard`](https://github.com/thomaschampagne/zwiftboard) (MIT) — so the bridge now writes the plain `RideOn` every three seconds, and treats a **failed write** as the only sign that the session ended. This is very likely the real cause of the *"drops after a minute"* report, which had been blamed on the controller lock.
- **The activation is complete, not just started.** A Click v2 streams its buttons only after the whole exchange: the plain `RideOn`, then `00 08 00`, then `00 08 10`, written in that order. The bridge used to send the first frame and wait, which works until it does not.
- **`i` and `k` were the wrong way round for MyWhoosh.** `shift up` is `k` and `shift down` is `i` there, and the public shortcut tables disagree on the direction. The defaults follow the profile shipped by `zwiftboard`, written against a Click v2 and MyWhoosh.
- **The address a phone is told to type could not reach the bridge.** The console address, and the URL encoded in the QR code, came from the first non-loopback interface whose name was not on an exclusion list — compared case-sensitively. Windows names the overlay adapter `Tailscale`, so the exclusion missed it and the screen advertised the VPN address: a phone on the home Wi-Fi opened a URL that resolves nowhere, and nothing on screen said why. The choice is now a pure function in `app/lib/net/local_address.dart`: it prefers a private LAN address, refuses link-local (`169.254/16`) and carrier-grade NAT (`100.64/10`) addresses whatever the interface is called, and skips the virtual switches (Hyper-V, VMware, WSL) that enumerate first on some Windows machines. Measured on the machine that produced the bug: `192.168.1.18` is chosen over `100.76.28.61`.
- **A press sent by a connected application was decoded, counted and dropped.** `NetworkPublisher._onEvent` handled connection, disconnection and errors, but not `TransportActionReceived`; only the console relay did. An application that connected and pressed a button was counted as *1 client(s)*, its frame was decoded, the gear did not move, and no error existed anywhere — the worst shape a failure can take. A press from a peer now takes the same path as a message typed in a console, so the gear engine and the local injection both see it.
- **The phone route could never reach the bridge.** The QR code opened the hosted page, which is served over `https://`, and a browser refuses to open a `ws://` socket from an `https://` document: the mixed content rule fires before the bridge sees a byte. The code was right, the bridge was running, and the only feedback was *"the bridge refused the connection: check the address and the code"*, which sent the rider to check a code that was correct. The bridge now serves the console document itself at `GET /` on its relay port, so the page and the socket share one origin, and the QR code points at `http://<bridge>:47124/?token=...`. The document is one file with no dependency and no build step, because a phone on a home network may have no internet at all. `transports/lib/src/console_page.dart`, `docs/console.md`. The hosted page also stops offering a form that cannot work: it says that an https page may not dial a bridge, and points at the `http://` address instead of reporting a refused code.
- **A Bluetooth failure is no longer a stack trace.** Tapping *Choose a controller* on a machine without a radio produced `FlutterBluePlusException | scan | web-code: 0 | Null check operator used on a null value`. A rider can only read that as "the application is broken", and it is wrong: the machine has no radio, and no retry changes it. Failures are now mapped to a sentence with a remedy, and a page that cannot use Web Bluetooth at all (plain `http`, or a browser without the API) says so before the button is pressed instead of failing after. `app/lib/ble/controller_error.dart`.
- **The Click v2 trap was invisible where it happens.** A Click stays silent until it has been paired once in the Zwift application for about three minutes, and the pairing screen said nothing about it, so a controller that connected and then did nothing looked like a bridge fault. The screen now names it before the rider pairs, and the unlock message names the application and the duration.
- **A suggestion that did not fit the bike.** The Gears screen offered *Quietest: 34/30* before the rider had described anything, which reads as the application not knowing that a single-cog setup exists: a Zwift Cog has one cog and cannot answer it. The suggestion now appears only once a chain has been described.

### Changed
- The wheel window a riding application may impose is 1800 to 2400 mm, and a value outside it is ignored rather than adopted: no bicycle has a 1200 mm wheel, so such a value is a misreading, and keeping the previous one keeps every gear usable.
- A gear the command cannot express, or one so easy that a training application would draw a stopped rider, is reported and not sent. Clamping is never an option: it hands the rider a gear nobody asked for.
- Ergometer mode is refused rather than followed: a target power and a gear contradict each other, and the machine obeys whichever arrived last.
- `docs/trainer-proxy.md` documents both routes side by side, with the acknowledgement timings and the three rules that follow from them.
- **A first screen a novice can follow.** The application used to open on the gear display, with publication on a tab called *Target* and no word about what to do inside MyWhoosh. It now opens on a guide whose four steps match MyWhoosh's own documented gesture — start the bridge here, open MyWhoosh, tap the OpenBikeControl icon in the top right, answer *Yes* — with the two steps the application can observe ticked as they complete, and the client count confirming that MyWhoosh really attached.
- A troubleshooting section in the application, listing the obstacles riders actually meet: networks that differ, Bonjour missing on Windows, Wi-Fi control refused on MyWhoosh for Android, a firewall, a controller still locked, and a trainer that MyWhoosh has paired itself.
- The README opens on the ride rather than on the architecture: four steps, a table of symptoms, and a paragraph on installing nothing.

### Changed
- The bottom navigation read *Start*, *Gears*, *Controllers*, *Network*, *Diagnostics* instead of *Trainer*, *Controllers*, *Target*, *Diagnostics*: *Target* meant nothing to anyone who had not read the specification, and the network step is what a rider looks for, not the application's target.
- **Four tabs, and the gear screen answers one question.** The codec test bench left the navigation bar for the bottom of the Network tab: it sat beside the gear a rider presses every ride, and that alone made the application look like something to configure. The gear screen now shows a large gear number, two tall shift buttons and the riding mode, with the four settings behind one expander instead of six buttons of equal weight. The shift buttons are disabled at the ends of the ladder, because a press that does nothing reads as a broken application when the largest gear is simply already engaged.
- **The parked gear is asked once, then folded away.** The card keeps its size only while unanswered; afterwards it is a single line with a *Change* button, which puts the shift buttons back in view on a phone. Choosing the chainring alone no longer does nothing: the half answer is held until the cog completes it. The start screen opens the same question in a dialog, so a first-time rider answers it without hunting for a tab, and the browser build now says it there too, having previously never mentioned it.
- Every screen carries a *Ready* or *Not ready* badge, judged on the bridge running. The parked gear is deliberately **not** part of that verdict: on the route a rider rides today MyWhoosh does its own virtual shifting and the bridge only forwards buttons, so a rider who never answered the chain question still shifts perfectly, and a Zwift Cog user has one cog and nothing to answer. Counting it would have shown *Not ready* over a working setup. The answer to "why is nothing happening" used to live on a tab the rider had to guess.
- The chain question is offered as *optional*, with the reason in one sentence, instead of being announced as a pre-condition (*Where is your chain? (optional)*, *Optional: tell the app where your chain sits*). A red icon and a bare question read as "you cannot ride yet".
- Controller states are named in words a rider uses (*Not connected yet*, *Connected*) instead of the code's names (`idle`, `ready`), and the scan button says *Choose a controller* where the browser opens its own device picker.

### Fixed
- A press sent before the training application connected no longer leaves a permanent error on screen: the transport still reports it, the publisher treats it as a hint, and an arriving client clears whatever fault came before it.
- The Bluetooth link used the wrong channels: it subscribed to the write-only characteristic, which never notifies, and wrote the handshake to the reply channel. Buttons arrive on the asynchronous channel and the handshake answer on the synchronous one, as `docs/controllers.md` now states.
- A controller that stays silent is reported as needing one pairing in the official application instead of leaving a connection that looks alive and does nothing.
- Frames now match the OpenBikeControl specification byte for byte: the length byte this project added after the type byte is gone, so an application that implements the specification reads our messages instead of a body length mistaken for a button identifier.
- The mDNS announcement carries the TXT record the specification describes (`version`, `id`, `name`, `service-uuids`, `manufacturer`, `model`) instead of short private keys, so a conforming browser finds the bridge and its model.
- Application info frames carry their format version byte, and a frame announcing another version is rejected instead of misread.
- The stream decoder works without a length field: a buffer that decodes whole is one message, two messages coalesced in one read stay apart, and an undecodable write no longer accumulates in the buffer of a peer.

### Added
- **The page can be the bridge**: an Isolated Web App — a signed bundle Chrome installs — is granted Direct Sockets, so the page opens a TCP server on 47123 and announces `_openbikecontrol._tcp` over mDNS exactly as the desktop bridge does. A training application discovers it and receives the same frames. Reproduced on Chrome 145: an announcement of 341 bytes left the page, a client connected, a click on *Shift up* arrived as button `0x01` pressed then released. `docs/browser-bridge.md` has the build, signing and install steps, and states the two platform limits: a page may send to a multicast group but not bind to it, hence a repeated announcement instead of query answers, and mobile browsers grant no Direct Sockets at all.
- `DnsPacket` and `DnsReader` in the core: the DNS-SD wire format is written once and used by both hosts, so the native responder and the page cannot drift. Reading back a packet is what the tests of each host assert against.
- **QR code on the bridge**: the Target screen shows a code that opens the published page with the bridge address and the console code already in the URL, so a phone connects by scanning instead of typing. Typing keeps working.
- **Console relay**: the bridge opens a WebSocket next to the TCP server, so a page can drive it. The address and a four letter code are shown on the Target screen; a console that presents a wrong code is refused before the upgrade. Actions typed on the page take the same path as a controller press, and the bridge pushes its gear state back so no console drifts from the real gear. This is the route that also works on an iPhone, where no browser exposes Web Bluetooth. Details: `docs/console.md`, and `transports/tool/console_bridge.dart` to check it without a controller.
- Browser build: the application compiles and runs in Chrome and Edge, pairs the controller over Web Bluetooth (through the browser's device chooser, with the service granted as an optional one), keeps the gear engine, gestures and diagnostics, and connects to a bridge as its console from the Target screen.
- `WebPublisher` and `InjectionBackend`: the publisher and the injector are now ports, so the same widgets run on a host with `dart:io` and on a host without it, without a platform conditional inside the interface.
- Web and Windows builds in CI: the page is published to GitHub Pages (HTTPS is required for Web Bluetooth), the Windows archive joins the `latest` release.
- The "needs unlock" hint: a controller that stays silent after the handshake tells the rider to pair it once in its official application.
- `ControllerLinkWatchdog`: plain-handshake fallback after three seconds, "needs unlock" after ten seconds of silence, reconnection after forty-five seconds without a frame. Pure logic in the core, tested without a radio.
- `docs/controllers.md`: the three channels, the three behaviours a controller can have, and the documented workaround for a Click v2 that drops after a minute.
- FTMS trainer proxy: control point codec, simulation parameters, target power and resistance, Indoor Bike Data.
- Virtual trainer that turns the application's requests into resistance setpoints for the real machine, through the gear engine.
- `tool/trainer_probe.dart`, a scripted ride without hardware, and `docs/trainer-proxy.md`.

### Added
- Linux keyboard and pointer injection through X11 and XTest, verified against a live X server.
- Key bindings for desktop hosts, so the same actions reach applications that only listen to shortcuts.
- `docs/injection.md` and `docs/ROADMAP.md`, including the port contract for Windows and macOS.

### Fixed
- The X11 injector no longer fails when the display is unavailable after a first attempt.

### Added
- Stable listening port (47123) and the local address shown in the application, so a client can be configured by hand.
- iOS: local network permission description and declared Bonjour service.
- iOS: the publisher listens without announcing, since multicast needs Apple's entitlement.

### Changed
- The network publisher takes an `advertise` flag instead of always binding the mDNS socket.

### Added
- Tap injection towards applications that only accept touches, driven by an Android accessibility service, with configurable relative positions for shift up, shift down, left and right.
- Readiness check before enabling injection, so a disabled service is reported instead of silently doing nothing.
- Encrypted controller sessions: ECDH P-256 handshake, HKDF-SHA256 derivation, AES-CCM frames, plain fallback.
- Two-button gesture detector: single tap shifts, double tap chooses a direction at an intersection.
- mDNS/DNS-SD responder in pure Dart (`DartMdnsAdvertiser`), shared by every platform.
- Network panel in the application: announcement, port, connected clients, direction buttons.
- Command line probe (`transports/tool/net_probe.dart`) to check the link without hardware.
- Continuous Android and iOS builds published as release assets.

### Fixed
- The direction buttons did not reach the injector.
- Android: missing `INTERNET` permission refused every socket.
- Android: multicast traffic was filtered without a multicast lock.
- Android: every CI build was signed with a different key, which prevented updates.
- mDNS: the announced service type lacked the `.local` suffix and stayed invisible to browsers.
- mDNS: container and tunnel addresses were announced, slowing down connection attempts.
- mDNS: the socket leaked when the announcement was replaced.

### Changed
- Android packages are signed with a stable community key so updates install over the previous version.
