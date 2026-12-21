# Pulse

Native, read-only hardware and system monitoring for macOS. Built with Swift,
SwiftUI, Swift Charts and focused AppKit/IOKit integration. Monitoring stays on
your Mac and needs no runtime developer tools, Homebrew packages or internet.

![Pulse Overview](docs/screenshots/Overview-Light.jpg)

## Version 1.0.0 · build 4

[View the dashboard](docs/screenshots/Overview-Light.jpg) · [How history is stored](Sources/PulseCore/History.swift) · [Test evidence](docs/Test-Results.md)

Pulse is a native macOS monitor that keeps readings on the Mac. A shared collector feeds the window and menu bar. The history store serializes writes to SQLite, and unavailable measurements carry an explanation.

**Preview status.** The [v1.0.0 downloads](https://github.com/jacob-amey/pulse/releases/tag/v1.0.0) are ad-hoc signed. Gatekeeper may block them. To review from source with a compatible macOS SDK, run `swift test` and `swift build -c release`. See [toolchain and hardware limits](docs/Development.md).

Minimum deployment: macOS 14. Universal arm64/x86_64 compilation completed.
Runtime tested: Mac14,5, Apple M2 Max, 32 GiB RAM, macOS 27.0.1 (26A434).
Intel, older macOS and other Macs remain untested.

## Features

- CPU totals and per-core activity, core tiers, load, uptime and process usage.
- GPU activity, shared memory, frequency/residency where verified.
- RAM categories, pressure, swap, paging and process physical footprints.
- APFS/mounted storage, disk and network rates/totals, internal NVMe health.
- Verified SMC/HID temperatures, fans, battery and accurately scoped power.
- Customizable Overview blocks, sensor favorites and up to six menu-bar readings.
- One-minute to 24-hour history, chart inspection, keyboard-readable samples and
  CSV/JSON exports with honest gaps and covered-time statistics.
- Native Settings, optional launch at login, light/dark appearance and keyboard
  controls. No privileged helper or hardware writes.

## Install and use

1. Download Pulse-1.0.0.dmg from this repository's Releases and open it.
2. Drag Pulse to Applications, then open it. The dashboard starts collecting real
   readings automatically as your normal user.
3. Use Settings for units/appearance, and Customize (Command-J) for block order,
   visibility and menu pins. Command-Shift-P pauses monitoring; Command-Q quits.

Read the signing notice above before using a downloaded preview. See
[Quick Start](docs/Quick-Start.md) for macOS's trusted-copy approval flow and
uninstall instructions. Closing the dashboard leaves economical menu monitoring.

## Accuracy and coverage

Only separately validated, fresh readings are offered as available. Unsupported,
permission-dependent, temporary and stale states are distinct from valid zero.
Discovery is cached per hardware/OS and revalidated after wake.

Apple Silicon GPU memory shares RAM; dedicated VRAM is not invented. Energy-model
component power is an uncalibrated estimate enabled only on the verified driver
build. Package/DRAM power, wall consumption and Neural Engine utilization lack a
verified source. Sensor coverage varies by Mac. See the
[capability matrix](docs/Telemetry-Capabilities.md).

## Engineering

A shared collector actor supplies every screen and menu pin. Hardware-specific
capabilities require verified fresh samples; bounded SQLite history preserves
extrema and missing coverage. Updates adapt to visibility and collection cost.
Read the [architecture and design decisions](docs/Architecture.md) for the data
flow, scheduling tiers, persistence model and telemetry tradeoffs.

<details>
<summary>Dark appearance, Memory and customization</summary>

![Dark appearance](docs/screenshots/Overview-Dark.jpg)

![Memory details](docs/screenshots/Memory.jpg)

![Customization](docs/screenshots/Customization.jpg)

</details>

## Build, test and release

The tested toolchain is Xcode 27/macOS 27 SDK/Swift 6.4, Swift 5 language mode.
On a Mac with suitable developer tools:

```sh
./script/build_and_run.sh
./script/test.sh
./script/package.sh
./script/verify.sh
./script/export_source.sh
./script/format.sh --check
```

No external Swift package dependencies are declared. Build products stay in
work/ and outputs/. Installed Pulse does not need these directories.
See [development instructions](docs/Development.md),
[distribution procedure](docs/Distribution.md), and
[contributing](CONTRIBUTING.md).

## Verification and known limits

34 tests passed, and the exact Release executable completed a 15-minute unlocked
ordinary-use run without a crash or lost collector. Final three-minute mode
measurements used about 0.309% of one CPU core on Overview, 0.447% in Memory, and
0.056% with the dashboard closed. Physical footprint was roughly 129–153 MiB in
those modes; RSS is a different, higher measure and reached about 496 MiB after
extensive export/UI testing. These observations are not calibrated power tests
or proof that every resource improved.

Audible VoiceOver, exact live menu-item pixel transitions, physical sleep/login/
reboot, other hardware/OS versions, fresh-user testing and day-long leakage are
unverified. Simulated wake recovery and native accessibility descriptors were
tested. Detailed evidence is in [verification](docs/Verification-Report.md),
[acceptance](docs/Acceptance-Report.md), [test results](docs/Test-Results.md), and
[release notes](docs/Release-Notes.md).

## License

MIT. See [LICENSE](LICENSE) and [third-party notices](docs/THIRD-PARTY-NOTICES.md).
Pinned Stats/macmon research references and their required MIT notices are
retained in the source and installed bundle.
