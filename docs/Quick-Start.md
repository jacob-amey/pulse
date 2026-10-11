# Pulse 1.0.0 — Quick Start

1. Open Pulse-1.0.0.dmg and drag Pulse into Applications. If you already have Pulse installed, keep your existing copy until you choose to replace it.
2. Open Pulse from Applications. The dashboard appears and collects real readings automatically. Readings become available after separate valid samples verify access and freshness. No administrator access is required.
3. Open Settings to choose units, update interval, appearance, and optional launch at login. Use Customize in the toolbar to reorder, hide, or restore blocks and add menu-bar readings. Star sensors or show extra readings on Overview from Sensor Details. Command-J opens Customize; Command-Shift-P pauses/resumes monitoring. Expand Recorded Samples below a graph for a native table with timestamps, means and extrema. Escape closes detail and customization sheets. Use the export menu to save recorded history.

This build is ad-hoc signed for verified local use on the build Mac. It is not Developer ID signed or notarized. A downloaded copy can be blocked by Gatekeeper; use macOS System Settings → Privacy & Security → Open Anyway for a copy you trust. Do not disable Gatekeeper or system security. Broad distribution requires a Developer ID Application certificate and notarization credentials.

Pulse requires macOS 14 or later. Both arm64 and x86_64 are compiled. Actual runtime testing is on the M2 Max MacBook Pro (Mac14,5), macOS 27.0.1, 32 GB RAM. Older macOS and Intel hardware are untested.

Closing the window keeps the menu-bar monitor alive at economical frequency. Open Pulse from its menu-bar menu or Dock. Choose Quit Pulse to stop monitoring. Pulse is read-only: it does not change fans, power settings, drives, or processes.

History and a versioned capability cache are kept locally. History covers a rolling 24 hours (retention maintenance can lag by up to five minutes) in ~/Library/Application Support/Pulse/history-v1.sqlite. It preserves missing coverage and extrema. Default fast updates are every 0.5 seconds; processes run only in CPU, Memory, and Processes, about every two seconds. Slow hardware uses its own cadence. Exported charts and CSV/JSON contain bin statistics, not imaginary samples. No telemetry is uploaded.

Uninstall: disable Launch Pulse at login in Settings, quit Pulse, and move Pulse.app to Trash. To remove data too, delete ~/Library/Application Support/Pulse and the preferences domain com.pulse.monitor (~/Library/Preferences/com.pulse.monitor.plist). No privileged helper, launch daemon, kernel extension, or runtime package is installed.
