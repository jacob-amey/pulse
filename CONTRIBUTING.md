# Contributing

Use a Mac with a compatible Swift/macOS SDK; Xcode 27 and Swift 6.4 were used for
this release. Run `./script/test.sh`, `./script/build.sh debug`, and relevant
hardware/UI checks before proposing a change. `./script/build_and_run.sh` opens
the normal dashboard; `./script/package.sh` creates a universal ad-hoc package.
Production screens must always use real telemetry. Fixtures belong in tests.

Keep hardware providers read-only and isolated. Document units, source, scope,
freshness and direct/derived status. Preserve missing/zero distinctions and
counter resets, and do not extrapolate one Mac's key mappings to other models.
Maintain third-party attribution when adapting code. Prefer native macOS
controls and preserve keyboard/accessibility roles.

For a bug report, include app version/build, macOS version/build, Mac model/chip,
the affected page/metric, reproduction steps and expected/observed behavior.
Review screenshots/exports before sharing. Serial numbers, passwords, process
arguments, personal history and network addresses are not needed.

Passing fixtures is separate from testing actual hardware. Describe both and
identify untested platform/permission states. Follow docs/Distribution.md for
credential-dependent signing and release validation.
