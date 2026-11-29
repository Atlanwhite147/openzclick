<div align="center">

<img src="docs/logo-1024.png" alt="openzclick logo" width="128" height="128">

# openzclick

**Use your indoor cycling controller buttons with MyWhoosh.**

openzclick lets the buttons on your handlebar controller change gear in
MyWhoosh. It works on a Windows PC today.
Download one file, `openzclick-setup.exe`, and you are done.

</div>

![Zwift Click to the bridge over Bluetooth, the bridge to the training application over the local network](docs/readme-flow.svg)

openzclick runs on the same PC as MyWhoosh. It listens to your controller over
Bluetooth and tells MyWhoosh when you press a button. No account, no
subscription, no cable, no driver.

## Watch it first

[![openzclick on Windows at the end of the install: MyWhoosh connected, the Riding state, the controller battery](docs/tuto-windows.jpg)](https://github.com/Atlanwhite147/openzclick/releases/latest/download/openzclick-tuto-windows-1080p.mp4)

[Watch the 80 second tutorial (MP4)](https://github.com/Atlanwhite147/openzclick/releases/latest/download/openzclick-tuto-windows-1080p.mp4),
from the installer to the first gear change, with English subtitles.

## Windows, the easy way

This is the one path tested on real hardware. Follow it in order.

1. **Download `openzclick-setup.exe`** from the
   [releases page](https://github.com/Atlanwhite147/openzclick/releases/latest)
   and double click it. If Windows says *Windows protected your PC*, press
   **More info**, then **Run anyway**. No administrator password to type.
2. **Open openzclick** from the Start menu. It opens in **Simple** mode, one
   screen with one button.
3. **Connect the Click first.** Press a button on your controller so it wakes up,
   then press **Pair controller** and wait for it to say *Connected*.
4. **Then open MyWhoosh**, with the **Open MyWhoosh** button or from the Start
   menu, and go to the device connection screen before you start a ride. Tap the
   round OpenBikeControl icon in the top right corner, then answer **Yes**. The
   icon turns blue.
5. **Ride**: your buttons change gear.

The order matters: the controller is connected before MyWhoosh looks for it.

Two signs the link is up: the icon in MyWhoosh is blue, and openzclick says
*MyWhoosh connected*. Switch to **Advanced** in the top bar for the gear ladder
and the bench; nothing there is needed to ride.

## Other platforms

Windows is the only easy path today. The rest exist but ask more of you.

| Platform | How hard |
|---|---|
| Windows | easy |
| macOS | a few clicks: the app is not signed, so you allow it once, and give Bluetooth permission again after each update |
| Android | a few clicks: install the APK, then accept *install from this source* |

Supported today: **Windows, macOS, Android**. There is an iPhone build, but it
is not supported: no iPhone has been tried with a real controller, and Apple has
not granted the multicast entitlement, so the bridge cannot announce itself on
the network from a phone. An iPhone still makes a good console: open the address
the bridge shows and drive it from there
([docs/console.md](docs/console.md)).

Files for all of them, and what each one does, are on the
[releases page](https://github.com/Atlanwhite147/openzclick/releases/latest).

## If it does not work

| What you see | What to do |
|---|---|
| MyWhoosh does not see openzclick | Both must be on the same Wi-Fi network, on Windows. Wi-Fi on the PC and Wi-Fi on the router, not a mobile hotspot. |
| Windows asks about a firewall | Allow openzclick on private networks. Without it, MyWhoosh cannot reach it. |
| MyWhoosh says connected, but the buttons do nothing | The controller is not paired. Open **Controllers**, press **Scan**, and press a button on the controller so it wakes up. *Nothing answered* means it was asleep. |
| It disconnects after a minute | Some controllers need one first pairing inside the Zwift app: open Zwift, leave it about three minutes, then come back. |
| The gear changes in openzclick but not in MyWhoosh | MyWhoosh has taken the trainer for itself. Let MyWhoosh own the trainer, not openzclick. |

Something else? Open **Controllers**, press **Copy device report**, and send it
with your question: it carries what is needed to help you.

<div align="center">

| First start | Gears | Controllers | Start |
|---|---|---|---|
| ![First start](docs/screenshots/onboarding.png) | ![Gears](docs/screenshots/gears.png) | ![Controllers](docs/screenshots/controllers.png) | ![Start](docs/screenshots/start.png) |

</div>

## What is missing

The iPhone build has never been tried with a real controller, and it is not
supported.
The left pod of a pair has only been tested on the right one.
Becoming the trainer itself is not written yet.

## Learn more

[docs/](docs/) has the details this page keeps short: platform support,
architecture, the protocol, and how to contribute.

## License

MIT, see [LICENSE](LICENSE).
