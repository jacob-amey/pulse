# Pulse 1.0.0 · implementation report

The release retains Pulse's ten-section sidebar and card dashboard. Improvements
focus on accurate capabilities, stable presentation, durable customization and
collection cost. This report describes the final build 4 behavior; detailed
engineering decisions are in [Architecture](Architecture.md), and observed test
results and limits are in [Verification](Verification-Report.md).

| Area | Final implementation |
|---|---|
| Baseline | Matched Overview, Memory and closed-dashboard observations; native per-process resource counters and recorded configuration. |
| Menu stability | Cached fixed-width AppKit template canvas, right-aligned monospaced digits, fixed icon/baseline positions; boundary and clipping tests. |
| Native presentation | Semantic colors, SF Symbols, consistent opaque cards, native Settings/tables/switches, adaptive system chrome and accessible chart descriptors. |
| Refresh behavior | Shared actor snapshots, monotonic deadlines, 0.5-second fast sampling, tiered slow providers and demand-driven process work. |
| Labels | Repeated healthy Live labels removed; useful collecting/stale/unavailable status remains visible. |
| Customization | Block visibility/order, supported extra readings, favorites, up to six menu pins and default restoration; versioned preferences. |
| Memory and processes | Clear RAM denominator, aligned numeric columns, PID/start identities, stable ranking, sorting/search and keyboard selection. |
| Graphs | Real timestamps, segmented gaps, stable scales, bounded point counts, covered-time means and preserved extrema. |
| Capabilities | Hardware/build-bound cached discovery, two distinct validated samples, truthful availability and bounded wake revalidation. |
| Insights | Sustained thresholds and hysteresis; conditional review advisories for recognizable interactive apps, system-process protection. |
| Verification | 34 tests, actual-Mac recovery, native controls/persistence/exports, independently launched final package and 15-minute soak. |
| Optimization | Cached lookups/images, pruned readers, batched SQLite work, bounded caches and reduced hidden/background work. |
| Release | Universal app, DMG/ZIP/source packages, checksums, instructions, screenshots, evidence and preserved third-party notices. |

The final verification pass repaired accessibility metadata, stale/zero display,
RAM denominators, counter overflow, supported-slot rearrangement, per-direction
I/O availability, history extrema across flush boundaries and orderly shutdown.
Actual export testing identified an isolated compacted sample incorrectly losing
its value when covered time was zero. Build 4 preserves that value, and regression
and actual-history CSV/JSON checks confirm the repair.

Source preparation adds consistent formatting and a clean documentation structure
without changing that app behavior. Compiler syntax comparison, fresh tests and
universal compilation validate the source cleanup. The packaged app is unchanged.

Local release gates passed within the documented scope. Precise live menu pixels,
audible VoiceOver, physical sleep/login/reboot, a fresh OS user and other Macs/OS
versions are unverified. Current binaries are ad-hoc signed; Developer ID signing
and notarization remain external distribution prerequisites. No helper, daemon,
hardware-write feature, external runtime package or network service is installed.
