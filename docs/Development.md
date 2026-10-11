# Development

Pulse is a Swift Package with four focused modules and no external package dependencies.
The tested toolchain is Xcode 27, macOS 27 SDK and Swift 6.4 in Swift 5 language mode.
The deployment target is macOS 14. Installed Pulse requires only macOS and its bundled
resources; developer tools are needed to build the source.

## Build and run

From the repository root:

```sh
./script/build_and_run.sh   # Development app and normal dashboard launch
./script/test.sh            # Unit, presentation and current-Mac collector tests
./script/build.sh release  # Universal arm64/x86_64 application
./script/package.sh        # Release app, disk image and app ZIP
./script/verify.sh         # Bundle, architecture, linkage and integrity checks
./script/export_source.sh  # Clean source archive and available package checksums
./script/format.sh         # Consistent Swift formatting
./script/format.sh --check # Check formatting without editing files
```

The development application is placed in `work/build/Pulse.app`; final packages
are placed in `outputs/`. These directories and SwiftPM's `.build/` are ignored
by Git. Scripts run from their own repository root, independent of the caller's
working directory. No runtime Homebrew library or external Swift dependency is linked.

## Modules

| Module | Responsibility |
|---|---|
| Pulse | SwiftUI scenes, native controls, AppKit window/menu integration, Settings and exports |
| PulseCore | Collector actor, metric definitions, capabilities, counter deltas, insights and SQLite history |
| HardwareBridge | Read-only Objective-C interfaces to SMC, IOReport, HID, NVMe SMART and native counters |
| PulseProbe | Development telemetry/reference probe; excluded from the installed app |

The data flow and design tradeoffs are documented in [Architecture](Architecture.md).

## Hardware tests

The test suite combines isolated fixtures with a separately named actual-Mac
collector recovery test. Hardware coverage depends on the host and its access;
a passing parser fixture does not validate a sensor on another Mac. Use the
[capability matrix](Telemetry-Capabilities.md) when changing a provider and the
[verification report](Verification-Report.md) when preparing a release.

## Local data

Preferences use `com.pulse.monitor`. History is stored in
`~/Library/Application Support/Pulse/history-v1.sqlite`, with SQLite WAL sidecars;
capability metadata uses `capabilities-v1.json` in the same directory. Tests use
isolated temporary directories for persistence scenarios. Monitoring logs contain
short local lifecycle/error messages, not serial numbers or process arguments.

## Packaging and distribution

Local builds are ad-hoc signed with hardened runtime. The app is not sandboxed
because its read-only hardware/process sources require access outside the sandbox.
It runs as the logged-in user and installs no helper or daemon.

Follow [Distribution](Distribution.md) for Developer ID signing, notarization,
stapling and final package validation. A rebuild is a new artifact: verify its
actual installed copy before replacing a release. Do not treat ad-hoc integrity
as permission to claim ordinary Gatekeeper distribution readiness.

## Source style

`.swift-format` defines four-space indentation and a 100-character line length.
The configuration keeps formatting separate from source rewriting. The portfolio
cleanup changed presentation of the source, not collector/UI behavior. Compiler
parse comparisons, current tests and universal compilation verify that cleanup.
A test-only assertion improvement replaces unsafe unwraps with explicit failures.
