# Pulse 1.0.0 (build 4) — tests and coverage

**34 XCTest methods pass with zero failures**: 29 core fixtures, one actual-Mac hardware/recovery test and four native presentation fixtures. SwiftPM bundles report 30 + 4. Full log: Verification/Build4/Test-Results.log.

Core coverage includes measured rate deltas/first samples/counter resets/gaps/identity, valid zero vs missing/stale, energy integration, typed sensor/NVMe/APFS parsers, units/overflow, process physical-RAM denominator, capability cache/two-sample verification/freshness/bounds, scheduling, layout normalization/reordering, sustained insight/hysteresis/system-process protection, weighted history/extrema/persistence/retention/isolated clearing/corruption recovery and CSV/JSON escaping. New build-4 regression checks zero-duration isolated measurements survive compaction, genuine zero stays zero, old equal-extrema singleton data recovers and exports retain the true value without covered time.

The separately named actual-Mac test reads hardware, confirms normalized CPU/user-system-idle sum, initial per-direction I/O gaps/aggregates, denied/blocked source metadata, legacy-power exclusion and reset/recovery through the real wake entry point. It does not suspend the physical Mac. Production has no fixture mode.

AppKit fixtures test fixed menu canvas dimensions and clipping across integer digit counts, decimal watts, multiple pins and unavailable values. Accessibility fixtures instantiate actual native chart descriptor objects and validate gap separation, extrema, units, timestamps and empty states. They do not prove audible VoiceOver speech.

Development and universal Release builds, actual Run entry point, strict ad-hoc codesign, architectures/deployment/bundle/icon/notices/system-only library linkage, DMG integrity and app/DMG/ZIP bundle identity pass. Final normal package launch and native UI checks, persistence, exact-final unlocked soak, matched resources and cleanup are described in Acceptance-Report.md and Verification-Report.md. Clear History user data was retained; isolated fixture deletion/recovery passes. Other Mac/OS and screen-reader-audio omissions remain explicit.

## Source preparation · October 11, 2026

The formatted source passed a fresh 34-test run (30 core, including one actual-Mac
collector recovery test, and four native presentation tests), with zero failures
and no compiler warnings. The accessibility test now uses explicit XCTest unwrap
assertions. Universal Release compilation for arm64/x86_64 passed. Formatting
lint, shell-script syntax and clean source export passed. Current source-preparation
logs are in `Verification/SourcePreparation/`. The packaged app remains the exact
October 10 executable; this pass does not claim a new packaged-app soak.
