# Pulse 1.0.0 (build 4) — final product acceptance
This pass preserves the ten-page sidebar, cards, real providers, customization and history. It adds focused correctness, accessibility and native-control improvements. Runtime hardware remains Mac14,5/M2 Max/32 GiB/macOS 27.0.1. Minimum macOS 14; both architectures compile, only this hardware/OS combination is runtime tested.

## Findings resolved
- Toolbar, inspect, placement, rearrangement and menu-pin controls now name their targets. Favorite stars are native Toggle controls with explicit favorite state. Menu picker buttons say Pin/Unpin and name the reading.
- Swift Charts supplies native AXChartDescriptor metadata using actual bounded history, separate coverage series, formatted timestamps/units and weighted statistics. Extrema are included in point descriptions. The expandable Recorded Samples native Table provides a keyboard alternative to dragging in a chart.
- Recent custom Canvas trends have an accessible range/time/latest-recorded summary. Process insight controls include the actual explanation and installed-RAM denominator.
- Physical-drive read and write coverage are independent. A missing/reset write counter cannot become a zero-write reading solely because reads are available. The actual-Mac test checks first samples and per-direction aggregate consistency.
- Current formatting suppresses non-live/stale readings, preserves a verified zero and avoids stale secondary values. Process RAM share stays unavailable until installed RAM is verified, positive and finite; resident-size fallback rows receive no share. Missing per-core values use a state label instead of a zero-filled progress bar.
- Formatting no longer traps at the rounded Double/Int64 boundary. Values beyond the integer formatter range carry an explicit bound prefix. Unit conversion rejects overflow instead of displaying an infinite result.
- Category history defaults choose a verified measurement and show a native empty state when none exists. Reordering skips unavailable slots while retaining saved identifiers.
- History extrema now include both measured endpoints used by trapezoidal averaging when an interval crosses a bin/flush boundary. The regression test checks the mean remains inside the measured range after persistence. Earlier recorded ranges are retained as originally stored; missing historical endpoints are not invented.
- Lifecycle binding happens during scene creation, so background launches do not rely on window appearance for graceful checkpoint/collector cleanup.
- Hidden/paused chart tasks end completely and restart on visibility changes; scales survive pause/resume. Recorded sample tables are built only when expanded. Main collector remains serial, off the UI thread; expensive discovery stays separate.
- Inspection tooltips use an opaque native background with Reduce Transparency. Opaque cards and system chrome remain readable. There are no numeric or rearrangement animations.
- Pause/resume, export results and history faults post native accessibility announcements only when the state changes. Numeric updates do not repeatedly announce.
- Escape dismisses sensor/customization sheets. Command-J opens Customize, Command-Shift-P pauses/resumes, Command-0 opens the dashboard. Native tables retain identity and explicit ranking controls.
- The default debug build script failed with macOS Bash 3.2's empty-array/nounset behavior. A nonempty build-command array fixes it; development and universal release builds were checked.

- Final native exports revealed an older compacted singleton mean becoming zero. Build 4 retains measured singleton values with zero coverage and recovers older equal-extrema samples; focused regression and actual exports pass.

## Native foundations
SwiftUI NavigationSplitView/sidebar List, window/menu/toolbar/Settings scenes, native Button/Toggle/Picker/Menu/TextField/Form/Table/DisclosureGroup/ScrollView, standard AppKit save/About panels, Swift Charts and Accessibility audio-graph descriptors, system SF Symbols/type/semantic colors. Custom cards/trends/status canvas remain focused presentation. Native window chrome adopts current system materials; no extra glass rendering was added. Accessibility labels do not replace control roles or keyboard behavior.

## Automated regression checks
34 XCTest methods passed: 29 core fixtures, one actual-Mac recovery test, two AppKit menu canvas fixtures and two chart descriptor fixtures. New tests cover stale/current formatting and genuine zero, integer/converted overflow, reorder behavior when unsupported slots intervene, accessible chart gap separation/extrema/units/timestamps, and empty charts. Existing rate/reset/energy/history/recovery/discovery/scheduling/insight tests also passed. Tests use fixtures only where explicitly named; production screens have no fixture mode.

## Refresh and persistence
Fast snapshots 0.5 s by default (configurable 0.5/1/2/5/10); relevant visible process views about 2 s; SMC 2 s; battery/capacity/Wi-Fi 15 s; HID/health/APFS 60 s. Economy uses at least 5 s with the dashboard closed and skips process scans. Visible chart query refresh is 1 s for one-minute windows, 2 s otherwise, with at most 240 bins. Chart tasks stop while hidden/paused.

Existing actor discovery runs at launch and optional SMAppService login launch, with a hardware/OS/provider-bound metadata cache and distinct valid samples before Live. Wake revalidates; mount events refresh topology only. No redundant boot daemon/helper is installed. Versioned preferences preserve layout/order/hidden/menu IDs and units/favorites. SQLite history persists bounded 24-hour coverage, extrema and time-weighted means; writes are batched and quit checkpoints.

Insights require sustained 30 s high usage (25% installed-RAM physical footprint or 150% one-core CPU), with 15 s lower-usage hysteresis. Only whitelisted interactive apps get conditional closing advice. Essential/unknown services get explanatory usage cues; no process action is added.


## Direct interface and daily-use verification

The packaged app was copied outside the checkout after DMG extraction/ejection and launched through macOS with Xcode and Terminal closed. Initial Collecting changed to real readings; normal first window/Dock presence and relaunch were inspected. No installed Applications copy was overwritten.

The build-3 native interface was inspected extensively in the unlocked session. Build 4 changes only the history singleton query/compaction repair and build metadata; affected exports/history plus preserved native flows were rechecked on build 4. The evidence separates these runs instead of treating a fixture or an older screenshot as a current hardware test.

Verified: Overview light/dark; native sidebar/toolbar/Settings; target-specific control names and favorite Toggle states; Memory summaries, chart inspection and aligned process RAM shares; Recorded Samples native table and actual arrow-key selection; pause/resume with stale masking and gap recovery; process search, both sort directions, explicit ranking, keyboard selection and scrolling during list changes; Favorites-only sensors, sensor details and history-window selection; customization arrows/hide/restore/default reset; native menu pin/unpin and saved state; temperature/transfer units and appearance persistence; launch-at-login register/unregister restored off; Clear History confirmation cancelled (real user history retained); CSV, JSON and diagnostics through native save panels with successful inline results; normal Command-Q/checkpoint/no orphan; relaunch retained history and customization.

Reduced Motion and Reduce Transparency were temporarily enabled in System Settings; chart inspection used a readable opaque label. Both, keyboard navigation and VoiceOver were restored to their original off state. Native keyboard/table roles were checked with keyboard navigation enabled temporarily. VoiceOver was attempted, but its native app/caption inspection timed out and the session reverted off. Audible speech and live audio-graph navigation remain **unverified**; chart descriptor objects, unit/time descriptions/gap segmentation and empty states are directly tested through native Accessibility APIs.

Native window-close/Dock reopen and the Settings shortcut were directly verified. Menu Open Pulse and Settings were confirmed in manual use. Exact live menu-item pixel transitions remain unverified; AppKit canvas tests verify fixed dimensions and text bounds at 0/1/9/10/99/100%, decimal values and multiple pins. Overview adapted from three to two columns when narrowed from 1180 to 881 points. The final window measured 1180×1046; a 640-point-height layout was not tested. About reports version 1.0.0 (4).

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

Local release gates 1–10 pass within the documented scope. Distribution signing/notarization is externally blocked. The acceptance session ended with a clean quit and checkpoint. Full platform/telemetry/untested limits and package evidence appear in Verification-Report.md.

## Platform references

[Apple accessible charts](https://developer.apple.com/documentation/swiftui/view/accessibilitychartdescriptor(_:)), [AXChartDescriptor](https://developer.apple.com/documentation/accessibility/axchartdescriptor), [native accessibility announcements](https://developer.apple.com/documentation/accessibility/accessibilitynotification/announcement), [Reduce Transparency](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducetransparency), [Reduce Motion](https://developer.apple.com/documentation/swiftui/environmentvalues/accessibilityreducemotion). Actual SDK declarations were checked for the macOS 14 deployment surface.
