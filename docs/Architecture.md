# Architecture and engineering decisions

Pulse presents a native dashboard for the telemetry that a particular Mac can
reliably expose. Its central constraint is accuracy: an absent, stale or inaccessible
measurement must remain distinct from a valid zero. A second constraint is cost:
monitoring should not become a meaningful workload of its own.

## Data flow

```mermaid
flowchart LR
    H[macOS counters and hardware] --> B[Read-only providers]
    B --> C[TelemetryCollector actor]
    C --> V[Capability validation]
    V --> S[Coherent snapshot]
    S --> U[Observable UI store]
    S --> D[HistoryStore actor / SQLite]
    U --> O[Dashboard and detail views]
    U --> M[Cached menu summary]
    D --> G[Bounded charts and exports]
```

`TelemetryCollector` owns native handles and provider state. One serial sampling
loop produces a snapshot for every consumer, so a dashboard card and a menu pin
reuse the same reading. Heavy collection and SQLite work are isolated from the
main actor. The observable store publishes the resulting snapshot, with process
rows changing only when a new process sample arrives.

## Metric contract

Each metric has a stable ID, category, unit, provider, direct/derived flag,
hardware applicability, permission requirement, sample timestamp, freshness
limit, status and definition. Consumers inspect status before formatting a value.
The status model distinguishes collecting, live, stale, temporarily unavailable,
unsupported, permission-dependent and externally blocked measurements.

Rates use counter differences and measured monotonic time. First observations,
resets, long gaps and changing identities produce missing intervals rather than
false spikes. Whole-system CPU is normalized to 0–100%; process CPU treats one
logical core as 100%, allowing multithreaded processes to exceed 100%. Process
memory share is physical footprint divided by installed RAM. Resident-size
fallback rows are labeled and do not produce footprint-based advisories.

## Hardware discovery

Capability discovery is part of the existing application lifecycle. Optional
launch at login uses `SMAppService.mainApp`; a second daemon would duplicate
collection and add installation/privilege complexity without improving the
interactive dashboard. No privileged helper is shipped.

The discovery cache is bound to model, chip, OS build and provider revision. It
stores typed SMC descriptors and verified capability metadata, never a current
value for display. Two distinct fresh samples must pass finite-value, unit,
plausibility, source and timestamp checks before a measurement is available.
Discovery and warm-up are repeated within bounded limits after wake. Mount events
refresh storage topology without forcing a complete sensor scan.

Undocumented interfaces are contained in the hardware bridge/provider boundary.
SMC exposes enumeration, metadata and reads; there is no fan-control/write path.
IOReport, HID and NVMe readings retain their scope and raw identifiers. Known key
names alone are insufficient evidence of a working reader. The
[capability matrix](Telemetry-Capabilities.md) records the observed host and the
unsupported or permission-dependent categories.

## Scheduling and overhead

| Work | Normal visible cadence |
|---|---|
| CPU, RAM, GPU activity, disk and network counters | 0.5 seconds by default |
| Processes in visible CPU, Memory or Processes views | About 2 seconds |
| SMC readings | About 2 seconds |
| Battery, capacity, Wi-Fi and device batteries | About 15 seconds |
| HID sensors, NVMe health and APFS topology | About 60 seconds after warm-up |
| Closed dashboard in economical mode | At least 5 seconds; process collection skipped |

Monotonic deadlines skip missed ticks rather than launching overlapping jobs or
catch-up bursts. Hidden Overview cards maintain no trend arrays. Menu rendering
is cached until its formatted content changes. The only collection subprocess is
the fixed Apple `diskutil apfs list -plist` topology query, with a three-second
deadline and cleanup; fast telemetry uses persistent native collectors.

The final measured Release application averaged 0.309% of one CPU core on
Overview, 0.447% in Memory and 0.056% with the dashboard closed in matched
three-minute observations. Physical footprint was approximately 129–153 MiB in
those modes. RSS includes different/shared mappings and was higher. These are
single observations on the M2 Max test Mac, not battery-life or calibrated power
measurements. Full counters, methodology and tradeoffs appear in
[Verification](Verification-Report.md).

## History and graphs

`HistoryStore` owns SQLite and pending bins. It integrates adjacent valid samples
using the trapezoidal rule, storing covered time, minimum and maximum separately
from the displayed value. Missing intervals start new segments. Energy integration
uses valid power samples and avoids counting the same interval twice.

Retention is 24 hours: five-second bins for recent history and minute bins for
older history. Maintenance runs in batches; chart queries return at most 240
points. Only one pending history-write task applies backpressure. On quit, pending
bins are flushed and the database is checkpointed. A crash can lose the pending
tail; the UI does not invent coverage to fill it. Corruption recovery preserves
the damaged database locally before creating a fresh one.

Charts use real timestamps, stable percentage/RAM scales, consistent units and
segmented lines. Inspection provides timestamps and values. A native recorded-
samples table supplies keyboard access alongside the graphical presentation.

## Native presentation and durable customization

SwiftUI supplies navigation, Settings, controls, tables and charts. AppKit is used
for narrowly scoped integration: window lifecycle, save panels, menu images and
accessibility chart descriptors. Semantic colors, SF Symbols, monospaced digits
and opaque metric cards adapt to appearance and accessibility settings. Native
window chrome uses the system's glass presentation where supported; custom
high-cost glass effects are unnecessary for numeric cards.

Menu percentage cells have a fixed 66-point width, right-aligned monospaced digits
and fixed icon/baseline coordinates. Template images avoid label remeasurement
when values cross 9/10/100%. Tests cover those boundaries, missing values, decimal
readings, multiple pins and clipping. Exact live pixel transitions remain outside
the directly verified scope.

Versioned preferences store stable IDs for block order, visibility, favorites and
up to six menu pins, including saved unit descriptors. Normalization removes
invalid/duplicate entries. Unsupported items are omitted from available pickers;
saved readings that temporarily disappear retain truthful status and stable
geometry. Process rows use PID plus start time, preserve ranking during updates
and expose explicit sorting/reranking controls.

## Advisory insights

An insight requires at least 30 seconds of sustained physical footprint at
25% of installed RAM or CPU at 150% of one logical core. It clears after at least
15 seconds below both 20% RAM and 100% CPU. Missing intervals and process identity
changes reset tracking. A conservative list of recognizable interactive apps can
receive a conditional suggestion to save work and close an unneeded application.
System/unknown services receive usage information without a closing recommendation.
Pulse never closes a process or changes hardware settings.

## Release boundary

The shipped executable is the verified 1.0.0 build 4 binary. The source cleanup
only reformats Swift syntax and improves documentation/export tooling; fresh tests
and universal compilation cover those changes. Original executable/package hashes
are retained in the release manifest.

The release passed its scoped local gates on Mac14,5/M2 Max/macOS 27.0.1. Other
Macs, Intel runtime, older macOS, physical sleep/login/reboot and audible VoiceOver
remain untested. Developer ID signing and notarization require external credentials;
the current ad-hoc binaries are a local preview. See
[Distribution](Distribution.md) and [Acceptance](Acceptance-Report.md).
