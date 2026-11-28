# Contributing to openzclick

Thanks for taking the time to help. This project stays useful only if it keeps working with real controllers on real applications, so reports from hardware are as valuable as code.

## Before you start

- Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [CONTRACTS.md](CONTRACTS.md). They describe the three modules and the interfaces between them.
- Look for an existing issue before opening a new one.
- For anything larger than a bug fix, open an issue first so the design can be discussed before code is written.

## Ground rules

1. **The core stays pure.** `core/` must not import `dart:io`, Flutter or plugins. If a change needs I/O, it belongs in `transports/` behind an interface.
2. **No brand specific logic in the core.** Devices are described by definition files, applications by their protocol, never by `if (brand == ...)`.
3. **Everything is tested.** New behaviour comes with unit tests; a bug fix comes with a test that fails before and passes after.
4. **Additions stay honest.** Do not claim support for a device or an application that has not been exercised. The README status table says what was actually run.

## Tests

Every module runs without a radio or a network. The counts below are what the suites report today:

| Module | Covers | Tests |
|---|---|---|
| `core/` | protocol, session, link supervision, gear engine, wheel-size scaling, mapping, gestures | 319 |
| `transports/` | mDNS responder, TCP server, console relay and the page it serves, FTMS trainer proxy, Wahoo wheel commands, Cycling Power; Bluetooth stays an interface | 137 |
| `app/` | pairing, gears, parked-gear setup, publishing, console, injection, device report, diagnostics on Android, Windows and macOS | 181 |

## Development loop

```bash
cd core && dart pub get && dart test
cd ../transports && dart pub get && dart test
cd ../app && flutter pub get && flutter analyze && flutter test
```

The CI runs exactly these commands, plus `flutter build apk` and an unsigned iOS build, so a green local run is a good predictor. The iOS build is not a supported target: it exists to keep the code compiling while Apple's multicast entitlement is pending and no iPhone has been tried with a real controller. Supported platforms are Windows, macOS and Android.

The CI pins the Flutter version (`flutter-version` in every workflow) instead of
following `stable`, and it pins the one this project is developed against. The
reason is a measured one: on 2026-11-12 the stable channel moved to 3.50.0, which
deprecates `package:flutter/material.dart` in favour of `material_ui`, and every
workflow started failing on `flutter analyze` while the same commands passed on
3.47.9. A toolchain that changes under a green build is not a toolchain: bump the
pin, migrate the imports in the same commit, and let the CI prove it.

## Reporting a controller that does not pair

Open a bug report and include:

- the controller model and firmware version;
- the platform and operating system version;
- the state shown in the **Controllers** screen (idle, scanning, connecting, ready, failed) and the exact error text;
- whether the session ends up `encrypted` or `plain`;
- the diagnostic log from the **Diagnostics** screen if a frame is decoded.

Never paste a pairing key, an API token or a personal identifier.

## Reporting an application that does not react

State the application, its version and platform. Run the network probe to separate the two halves of the chain:

```bash
cd transports && dart run tool/net_probe.dart 47123
```

If the probe is discovered and answers, the bridge is fine and the receiving side is the problem. If it is not discovered, the network is.

## Looking for a first task

`docs/ROADMAP.md` lists the work that is well bounded and useful. The macOS injector is the one that blocks the most riders now that Windows is done: it is one file implementing `KeyInjector`, with a test, and `docs/injection.md` says what the port has to respect.

## The most useful thing you can send: a device report

The machine this project is mostly developed on has no Bluetooth radio, so most rules are tested against a fake controller. Real hardware reports are what balance that. What closes that gap is not a description of a dropout — descriptions arrive incomplete — but the raw material: which services the device exposes, what its firmware calls itself, and the last frames it sent before going quiet.

In the application, open **Controllers** and tap **Copy device report**, then paste it into an issue. It carries the version, the host, the device name and identifier, the Device Information strings, the GATT tree with its properties, and the last 40 frames with their direction and timing. It contains no personal data: the timings are relative to the moment the link was made, not to a clock.

## Code style

- Dart formatting is enforced by `dart format`; run it before committing.
- Public API gets a doc comment that explains the behaviour, not the syntax.
- Commit messages follow `type(scope): summary`, for example `fix(android): request the multicast lock`.

## Pull requests

- One topic per pull request.
- Describe what was run to verify the change, with real output when possible.
- Update the README status table when behaviour changes.
- By submitting, you agree that your contribution is released under the MIT license.
