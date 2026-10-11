# Pulse 1.0.0 (build 4) — release verification

**Passed for verified local use on this Mac.** The Release app, packaged independent launch, implemented telemetry, native daily-use controls, persistence, 34 tests and exact-final unlocked 15-minute run pass the scoped local release gates. Developer ID signing/notarization remain **Blocked externally**. No default-Gatekeeper or other-Mac distribution readiness is claimed. The acceptance session ended with a clean quit and checkpoint.

## Explicit release gate

| Criterion | Result | Evidence |
|---|---|---|
| 1. Release build | Passed | Universal arm64/x86_64, version 1.0.0 (4), minimum macOS 14; development and Release builds pass. |
| 2. Independent packaged launch | Passed | Actual final DMG copied to /private/tmp/Pulse-1.0.0-Build4-Verified, image ejected; normal launchd parent/no arguments; app/DMG/ZIP bundle hashes identical. |
| 3. Real and semantically correct telemetry | Passed, scoped | Actual-Mac CPU/wake/per-direction disk test; provider/source definitions; correct missing/zero/rates/RAM denominator; weighted history/extrema/singleton recovery tests and native exports. Uncalibrated power scope is labeled. |
| 4. Deep-category conclusions | Passed | SMC/HID/IORegistry/IOReport/CLPC/NVMe examined; unavailable package/DRAM/wall/ANE activity, permission-dependent SSID and privileged reference prerequisites documented. |
| 5. Missing readings degrade | Passed | Fresh distinct-sample verification, real stale CPU-temperature state seen and later recovered, true fan zero, first/reset I/O gaps and simulated wake recovery; permission/unsupported metadata. |
| 6. Controls and daily use | Passed within observed scope | Actual native navigation, settings/units/appearances, tables/search/sort/keyboard, customization/pins/restore, pause/resume, exports, login register/unregister, close/reopen/quit; precise screen-reader/menu-pixel limits below. |
| 7. History/settings persistence | Passed | Actual relaunch retained modified configuration, units, favorites and history; restore verified; persistence/corruption/isolated-clear fixtures; final SQLite integrity/checkpoint. |
| 8. Tests and ordinary-use soak | Passed | 34 tests, zero failures; exact final 900+ second unlocked run without crash/app loss. Fixtures and actual hardware testing are identified separately. |
| 9. Monitoring overhead | Passed as measurement | Three matched 180-second modes and final 15-minute/settled follow-up measured; resource tradeoffs disclosed, no calibrated power claim. |
| 10. Artifacts/checksums/instructions | Passed | App, valid DMG, matching ZIP, complete source ZIP, SHA-256 manifest, current reports/matrix/notices and labeled screenshots. |
| 11. Signing/notarization | Blocked externally | Strict ad-hoc integrity passes; Gatekeeper distribution assessment rejects. No Developer ID Application credential or verified notarization. |

No final local build/test/package defect remains known after the scoped pass. “Passed” records the evidence here, not testing every Mac, every permission combination or an end-to-end screen-reader audit.

## Platform and installation scope

Declared macOS 14+. arm64/x86_64 compiled; only Mac14,5 Apple M2 Max (12 CPU cores, 8P/4E; 30-core GPU), 32 GiB RAM, two fans/internal NVMe, macOS 27.0.1 (26A434) runtime tested. Xcode 27/SDK 27/Swift 6.4, Swift 5 language mode. Intel, macOS 14–26, other Macs and a fresh OS user are untested. Only macOS frameworks/libraries and bundled resources are required after installation; no checkout, IDE, Homebrew, external scripts or internet service.

## Measured resources and final optimization

Native proc_pid_rusage counters were sampled every ten seconds. The source includes script/measure_resources.py to reproduce this development-only observation; it is not a runtime dependency. Each matched mode ran for 180 seconds on the same Mac with an 1180×830 window, Light, eight default blocks, CPU-only menu pin, 0.5-second fast interval and economical background mode. Processes are demand-driven; background measurement began after Command-W and retained the menu item. Earlier build-3 figures remain separate historical observations.

| Mode/build | CPU, one core | Physical footprint | Resident size (RSS) | Interrupt wakeups | Logical writes |
|---|---:|---:|---:|---:|---:|
| Overview / baseline 2 | 0.222% | 140.8–147.8 MiB | 298.3–298.6 MiB | 13.98/s | 1.170 MiB/s |
| Overview / final 4 | 0.309% | 147.9–153.2 MiB | 273.0–277.0 MiB | 12.54/s | 1.190 MiB/s |
| Memory / baseline 2 | 0.387% | 141.0–160.2 MiB | 297.7–315.6 MiB | 14.12/s | 1.176 MiB/s |
| Memory / final 4 | 0.447% | 129.4–137.5 MiB | 264.8–280.1 MiB | 13.51/s | 0.987 MiB/s |
| Closed dashboard / baseline 2 | 0.045% | 144.8–144.9 MiB | 303.0–303.2 MiB | 3.57/s | 1.101 MiB/s |
| Closed dashboard / final 4 | 0.056% | 134.3–145.6 MiB | 271.6–273.0 MiB | 3.53/s | 0.950 MiB/s |

These are single observations with other Mac workloads uncontrolled, not proof of a causal percentage improvement. The final CPU cost is below the 2%-of-one-core target in these modes. The physical-footprint target is evaluated using native physical footprint, not RSS; RSS can exceed 200 MiB. Additional native controls/accessibility descriptors and prior UI activity can retain framework caches. The Overview CPU result can be higher than baseline; this report does not claim every resource declined.

The exact final executable fea38362076657f9677ba3c3009d7d8a9db012086af89d28320de98648a91fd7, PID 13044, parent launchd/no developer arguments, remained alive for **900.008 seconds**, 91 observations, with no crash or app-loss event. The unlocked run included settled Overview, Memory, closed-dashboard monitoring and subsequent ordinary UI checks. Mean CPU **0.326% of one core**, child CPU **0.0113%**. After minute one, physical footprint **129.1–190.4 MiB**, RSS **265.2–371.4 MiB**. Interrupt wakeups **11.81/s**, idle wakeups **0.029/s**, logical writes **1.077 MiB/s**.

The settled final Overview follow-up at 881×830 points (separate from the matched 1180×830 modes) ran **180.007 seconds**: CPU **0.309% of one core**, physical footprint **138.6–156.5 MiB**, RSS **481.8–496.4 MiB**, footprint change after minute one **-17.89 MiB**. Raw observations are recorded separately in Verification/Build4/Settled-Summary.json. Changes in a mixed-view soak include view/framework allocations and are not by themselves a leak diagnosis. Bounded history, caches and rendered bins are verified by tests/source review; no day-long leak test is claimed. CPU, wakeups and logical I/O are proxies, not measured watts, calibrated Energy Impact, physical SSD writes or battery-life savings.

One collector actor shares coherent samples; monotonic deadlines avoid overlap/catch-up bursts. Expensive discovery is cached, native fast collectors persist, process enumeration stops outside relevant visible views, hidden trends are removed, chart tasks stop while paused/hidden, tables are built only when expanded, and actor history writes/maintenance are batched. No custom number animation or extra glass effect is added. The only collector subprocess is Apple's bounded read-only APFS discovery command.

## Direct interface and daily-use verification

The packaged app was copied outside the checkout after DMG extraction/ejection and launched through macOS with Xcode and Terminal closed. Initial Collecting changed to real readings; normal first window/Dock presence and relaunch were inspected. No installed Applications copy was overwritten.

The build-3 native interface was inspected extensively in the unlocked session. Build 4 changes only the history singleton query/compaction repair and build metadata; affected exports/history plus preserved native flows were rechecked on build 4. The evidence separates these runs instead of treating a fixture or an older screenshot as a current hardware test.

Verified: Overview light/dark; native sidebar/toolbar/Settings; target-specific control names and favorite Toggle states; Memory summaries, chart inspection and aligned process RAM shares; Recorded Samples native table and actual arrow-key selection; pause/resume with stale masking and gap recovery; process search, both sort directions, explicit ranking, keyboard selection and scrolling during list changes; Favorites-only sensors, sensor details and history-window selection; customization arrows/hide/restore/default reset; native menu pin/unpin and saved state; temperature/transfer units and appearance persistence; launch-at-login register/unregister restored off; Clear History confirmation cancelled (real user history retained); CSV, JSON and diagnostics through native save panels with successful inline results; normal Command-Q/checkpoint/no orphan; relaunch retained history and customization.

Reduced Motion and Reduce Transparency were temporarily enabled in System Settings; chart inspection used a readable opaque label. Both, keyboard navigation and VoiceOver were restored to their original off state. Native keyboard/table roles were checked with keyboard navigation enabled temporarily. VoiceOver was attempted, but its native app/caption inspection timed out and the session reverted off. Audible speech and live audio-graph navigation remain **unverified**; chart descriptor objects, unit/time descriptions/gap segmentation and empty states are directly tested through native Accessibility APIs.

Native window-close/Dock reopen and the Settings shortcut were directly verified. Menu Open Pulse and Settings were confirmed in manual use. Exact live menu-item pixel transitions remain unverified; AppKit canvas tests verify fixed dimensions and text bounds at 0/1/9/10/99/100%, decimal values and multiple pins. Overview adapted from three to two columns when narrowed from 1180 to 881 points. The final window measured 1180×1046; a 640-point-height layout was not tested. About reports version 1.0.0 (4).

## Findings fixed and regression coverage

34 XCTest methods: 29 core fixtures, one separately named actual-Mac recovery/CPU/storage test, two AppKit menu fixtures and two native chart descriptor fixtures. Added protections cover stale/current/true-zero formatting, integer/converted overflow, physical RAM denominators, rearrangement across unsupported slots, gap/units/timestamp/empty-chart descriptors, mean/extrema across persistence boundaries and isolated samples after downsampling. The actual-Mac test checks CPU normalization, first/reset disk rates, direction aggregates and the actual wake-reset entry point.

The final native export check found that earlier downsampling set an isolated zero-duration sample's mean to zero. Build 4 retains its real value with zero coverage and recovers older equal-extrema singleton values exactly; no duration or missing endpoint is invented. Native CSV/JSON exports were rechecked. Old positive-duration extrema from before the endpoint-range fix remain as originally stored; unavailable historical endpoints are not reconstructed. Bin timestamps denote the last measurement; a measured interval may cross a bucket/window boundary. CSV/JSON use canonical source units, independently of display units.

Native favorites, control labels, keyboard sample tables, sheet Escape, Command-J customization, restrained accessibility announcements, opaque reduced-transparency tooltips and early lifecycle binding are retained. The system-Bash development build issue is fixed and Run entry point checked.

## Telemetry, scheduling, discovery and insights

Working: whole-Mac/per-core CPU with user/system/idle, tier frequency/residency/load/uptime and processes; GPU driver utilization/shared memory/frequency/residency; memory categories/pressure/swap/activity/physical footprints; APFS/mount capacity, physical disk and per-interface rates/totals; SMC/HID temperatures, two fans and bounds/mode; internal NVMe temperature/lifetime health; battery/source/capacity/cycles/voltage/current/temperature; scoped firmware/DC-input and exact-build CPU/GPU/ANE energy-model power. See Telemetry-Capabilities.md and sanitized Capability-Registry.json.

No dedicated Apple Silicon VRAM, verified package/DRAM power, wall-outlet consumption or Neural Engine utilization is invented. CLPC power is an uncalibrated model estimate gated to the verified exact driver/OS build; frozen legacy energy stays stale and excluded from integration. Unknown sensor locations retain raw IDs. Battery health is raw full/design capacity; no macOS-smoothed condition is invented. Wi-Fi SSID lacks Location enablement; signal/noise/link work where verified. No connected peripheral supplied a usable battery percentage. ATA/USB health and other physical drives remain unvalidated.

Existing actor discovery runs at launch and optional SMAppService login launch, caches typed hardware/OS-bound descriptors and requires distinct fresh valid samples; wake revalidates, mounts refresh topology. No redundant boot daemon/helper is installed. All monitoring is read-only/unprivileged.

Fast snapshots 0.5 s by default (0.5/1/2/5/10 selectable); relevant visible process views about 2 s; SMC 2 s; battery/capacity/Wi-Fi 15 s; HID/health/APFS 60 s. Closed-dashboard economy uses at least 5 s and skips processes. Chart query refresh is 1 s for one-minute histories, 2 s otherwise, at most 240 bins; hidden/paused tasks stop. Versioned preferences save layout/order/hidden/menu IDs/units/favorites. SQLite keeps a rolling 24 hours (maintenance lag up to five minutes), five-second recent/minute older bins, covered-time weighting and gaps. A crash may lose the pending ten-second write tail.

Insights require at least 30 s at 25% installed-RAM physical footprint or 150% one-core CPU, with 15 s lower-use hysteresis. Only named interactive apps get conditional closure advice after saving work; essential/unknown services get usage context. No process action is added. Logic is fixture-tested; a live sustained closing recommendation was not forced.

## Remaining verification limits and shutdown

Audible VoiceOver/audio-graph navigation, precise live menu-item pixel transitions, actual reboot/login/sleep, denied OS authorization beyond available states, device unplug, additional GPUs/physical drives, other Mac/OS/Intel/fresh user, day-long leakage and calibrated power remain untested. Real collector wake-reset is tested as a simulated equivalent; sleep was not forced. Clear History actual deletion was verified only in an isolated fixture store; the real confirmation was cancelled.

The final normal Quit completed; no Pulse or collector subprocess remains, lifecycle checkpoint is logged and SQLite integrity is ok. Display units, default layout, menu pins, favorites and Overview page were restored, as were temporary accessibility settings. Native zoom left the final window at 1180×1046 points; its original height was 830. Temporary resource/log observers were stopped. No existing installation was overwritten, no external publication or security weakening occurred.

Open Pulse-1.0.0.dmg, drag Pulse to Applications when you choose to install/replace it, then launch. A downloaded/quarantined copy can be blocked by Gatekeeper. The prepared distribution script requires a Developer ID Application certificate/private key and valid notarytool credentials, then renewed signing/notarization/stapling/package verification. Ad-hoc signing is not Developer ID signing.

Uninstall: disable launch at login, Quit Pulse, move app to Trash; optionally remove ~/Library/Application Support/Pulse and com.pulse.monitor preferences. No helper/daemon/kernel extension requires cleanup.
