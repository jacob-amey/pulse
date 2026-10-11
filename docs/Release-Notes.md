# Pulse 1.0.0 (build 4)

The final acceptance pass adds native favorite toggles with explicit states, target-specific accessibility labels, accessible chart descriptors with units/timestamps/coverage gaps, and a keyboard-readable Recorded Samples table. Escape closes details/customization; Command-J opens Customize. Current stale values are suppressed, missing core activity is not drawn as zero, and process RAM share waits for a verified denominator. Large-value formatting fails safely. Physical-drive read/write availability is tracked independently. Unsupported slots no longer consume a rearrangement step. Hidden and paused charts stop their query tasks completely and preserve scale when resumed. Native accessibility announcements are restricted to meaningful state changes. Interval extrema now include the measured starting endpoint used by averaging across bin boundaries. Graceful lifecycle cleanup is attached before window appearance. The development build script now works with the system Bash version. Isolated zero-duration readings retain their measured value after downsampling; older equal-extrema singleton values recover without invented coverage.

34 tests pass. The corrected package completed native acceptance checks and an exact-final unlocked 15-minute run. Current measured comparisons and precise testing limits are in Acceptance Report and Verification Report. Earlier captures remain explicitly labeled by build.

This refinement keeps Pulse’s sidebar and card identity while adding a stable, fixed-size menu summary, up to six verified menu readings, saved Overview ordering and visibility, native customization controls, organized Memory/process views, stable process rankings, and sustained advisory insights.

Fast counters default to a 0.5-second clock-based cadence. Process enumeration runs approximately every two seconds only while CPU, Memory, or Processes is open. Closed-dashboard economy mode uses at least five seconds. Sensor discovery verifies distinct samples, caches hardware/build-specific descriptors, uses HID event timestamps, rechecks after wake, and removes unusable SMC keys from routine polling. Unsupported readings remain documented in diagnostics rather than offered as dashboard items.

Graphs use stable scales, bounded history, pending samples without forced disk writes, and explicit gaps. A missing sensor no longer splits unrelated history; paused readings become stale and resume resets counter baselines. Database maintenance is batched. Native macOS sidebar, toolbar, sheets and controls supply supported system materials; cards remain readable and opaque. There are no custom number animations. Export confirmations stay inline instead of presenting competing alerts in hidden windows.

Initial native macOS release with a normal dashboard window and Dock presence, ten sidebar destinations, compact menu-bar summary, native Settings and About, sensor favorites and Overview pins, sortable process/sensor tables, selectable history windows and CSV/JSON/diagnostic exports. Every production reading comes from this Mac; fixtures are confined to tests.

Baseline monitoring starts automatically as a standard user. The current Mac also exposes SMC temperatures and two fans, HID temperature sensors, GPU driver telemetry, CPU/GPU hardware residency and frequency, read-only NVMe lifetime health, and scoped CPU/GPU/Neural Engine energy-model power. Hardware providers are isolated and carry their own source, meaning, permission, sample-time, freshness and availability metadata.

History persists locally for 24 hours with bounded aggregation, covered-time weighting and explicit gaps. Settings, favorites, pins and last page persist. Closing the dashboard leaves economical menu-bar monitoring; explicit Quit checkpoints history and releases collectors. Optional launch at login uses SMAppService and is off by default.

## Meaningful limits

- macOS 14 or later is the declared minimum. arm64 and x86_64 are compiled; only M2 Max/macOS 27.0.1 was runtime tested. Intel, other Apple Silicon generations, macOS 14–26, a fresh OS user and a second Mac remain untested.
- Apple Silicon GPU memory shares system RAM. No dedicated VRAM is fabricated. Hardware residency and driver utilization have distinct definitions.
- M2 GPU frequency uses verified pmgr P1–P8 frequencies. Reserved trailing IOReport states are accepted only while they report zero residency; unexpected active states cause a missing reading.
- macOS 27 CLPC power is enabled only for build 26A434 with AppleT6020CLPC. CPU, GPU and Neural Engine values are energy-model estimates, not externally calibrated measurements. Unsupported combinations fail closed. Legacy CPU/DRAM/ANE counters on macOS 27 can freeze or emit discontinuities; they are marked stale and excluded from all power/energy calculations.
- Package/SoC total power, memory component power, wall-outlet consumption and Neural Engine utilization lack a verified usable source. PSTR is a firmware system estimate; PDTR is Mac-side DC input including charging. Neither is wall-outlet consumption. Adapter watts are rated/negotiated capacity.
- Temperatures retain raw keys when physical locations are unknown. Thermal state is separate from degrees Celsius. Decode sanity bounds are validation bounds for this indoor Mac, not universal safe-temperature limits.
- Battery capacity health is full-charge/design capacity, distinct from macOS's smoothed maximum-capacity estimate. Battery failure flags are not macOS Battery Condition; public IOPS health/condition keys were absent on this Mac. System Profiler's condition was checked as a reference but is not repeatedly polled by Pulse.
- Wi-Fi signal, noise and link rate work without Location access. SSID remains permission-dependent; Pulse has no Location request flow. No connected peripheral currently exposed a battery percentage.
- Native NVMe SMART works on the internal drive. ATA health and USB bridge pass-through are not implemented or runtime validated. SMART lifetime transfers are distinct from kernel counters and app-session energy.
- Process visibility is limited by ordinary macOS permissions. CPU uses one core as 100%, so a process can exceed 100%; whole-Mac CPU is normalized to 0–100%.

## Distribution status

The installation packages contain an ad-hoc-signed local app. Developer ID Application credentials and notarization credentials are absent; Apple Development credentials do not satisfy distribution signing. Gatekeeper rejects this ad-hoc app in distribution assessment, as expected. The local, unquarantined copied app launches normally. The supplied signing/notarization script prepares the remaining credential-dependent release work. No external publication occurred.
