# Platforms and verified hardware

What the README keeps to one line each lives here in full: which platforms run
which part, and what was actually measured, on which machine, with which
hardware.

## Capability matrix

Supported today: **Windows, macOS, Android**. The iOS column is kept because the
build exists, but iOS is **not supported**: nothing was verified on an iPhone.
The entitlement is no longer the reason: the system publisher announces without
it, and what is missing is a measurement, a game on another device connecting to
a phone that announces.

| Capability | Windows | Linux | macOS | Android | iOS (not supported) |
|---|:--:|:--:|:--:|:--:|:--:|
| Pair the controller, gears, left and right | ✅ | ✅ | ✅ | ✅ | ⚠️ unverified on an iPhone, always without an announcement |
| Belongs to you, no account | ✅ | ✅ | ✅ | ✅ | ⚠️ unverified on an iPhone |
| mDNS announcement + TCP server | ✅ | ✅ | ✅ | ✅ | ⚠️ the announcement is implemented through the system Bonjour publisher, no entitlement involved; never measured on an iPhone |
| Drive the bridge from a phone | ✅ | ✅ | ✅ | ✅ | ✅ console only, in a browser |
| Keyboard injection (no protocol support) | ✅ `SendInput` | ✅ X11 | ⚠️ `CGEvent`, not measured on a Mac | - | - |
| Tap injection (on-screen controls) | ❌ | ❌ | ⚠️ `CGEvent`, not measured on a Mac | ✅ accessibility service | ❌ |
| Bluetooth controller (GATT peripheral) | ❌ | ❌ | ❌ | ⚠️ written and compiled, never measured against an application | ❌ |
| Become the trainer (FTMS peripheral) | ❌ | ❌ | ❌ | ❌ | ❌ |

✅ verified · ⚠️ works with a platform constraint · ❌ not implemented, open to a
contributor

iOS has no synthetic input at all, and its announcement now goes through the
system Bonjour publisher instead of a multicast socket, which is why the Apple
entitlement is no longer what blocks it. **The Bluetooth radio has never been
exercised on an iPhone against real hardware**, and no iPhone has announced a
service to a game on another device, so the first two rows describe code that
builds, not a path a rider can rely on. An iPhone is useful as a console: the
bridge shows its address, the phone opens it in a browser.

## Measured on real hardware

| Where | What was verified |
|---|---|
| Windows 11, Click v2 (firmware `1.1.0`) | scan, connect, plain session, five buttons identified one at a time, `+` and `B` shifting end to end, a client on another machine reading the frames over the tailnet |
| Windows 11, injection | gear 10 → 11 → 10 from a console on another machine; a window that did not own the application received `i` then `k` |
| Android 13 | install, first frame, gear changes, direction from **Network**, tap injection through the accessibility service, announcement visible on the LAN, TCP handshake |
| macOS 26.6, Click v2 | scan, connect, the `RideOn` handshake, `+` and `B` changing the gear in MyWhoosh during a real ride; the keepalive write every three seconds |

The three modules run without a radio or a network. Still unverified: the
Bluetooth radio on iOS against real hardware, which is why iOS is not listed as
a supported platform ([CONTRIBUTING.md](../CONTRIBUTING.md) explains how to report
a controller that does not pair).

## Why a phone cannot be the bridge

A phone cannot be the bridge MyWhoosh discovers, because a normal web page may
not open a server. It can drive one: run the application on the computer where
MyWhoosh runs, tap **Start**, and scan the QR code in **Network**. The phone
opens the console the bridge serves itself, at `http://<computer-ip>:47124`
([console.md](console.md)).

## Builds

Only macOS is built automatically. The other files are built on request:

```
gh workflow run "Windows build" -R Atlanwhite147/openzclick --ref main
```

Same for `Android` and `iOS`. The iOS workflow still builds an unsigned `.ipa` of
an unsupported platform; it exists to keep the code compiling, not as a shipped
offer.
