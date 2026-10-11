import SwiftUI
import PulseCore
struct SettingsView: View {
    @Bindable var store: PulseStore
    @State private var confirmingClear = false
    @State private var customizing = false
    var body: some View {
        Form {
            if store.message != nil { Section { OperationMessage(store: store) } }
            Section("Monitoring") {
                Picker("Update interval", selection: $store.interval) {
                    Text("0.5 seconds · responsive").tag(0.5)
                    Text("1 second").tag(1.0)
                    Text("2 seconds").tag(2.0)
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                }
                Toggle("Use economical updates when the dashboard is closed", isOn: $store.economy)
                Text(
                    "Fast counters follow a clock-based cadence. Processes refresh every 2 seconds in CPU, Memory, or Processes. SMC uses 2 seconds; capacity and battery use 15 seconds; HID and health use 60 seconds. Economy mode uses at least 5 seconds with the dashboard closed."
                ).font(.caption).foregroundStyle(.secondary)
            }
            Section("Display") {
                Picker("Temperature", selection: $store.temperatureF) {
                    Text("Celsius (°C)").tag(false)
                    Text("Fahrenheit (°F)").tag(true)
                }
                Picker("Transfer rates", selection: $store.transferBits) {
                    Text("Bytes per second (KiB/s)").tag(false)
                    Text("Bits per second (Mbit/s)").tag(true)
                }
                Picker("Appearance", selection: $store.appearance) {
                    ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
                }
            }
            Section("Customization") {
                Button("Customize Overview and Menu Bar…") { customizing = true }
                Text("Reorder or hide blocks, restore your layout, and pin verified readings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Everyday use") {
                Toggle(
                    "Launch Pulse at login",
                    isOn: Binding(get: { store.loginEnabled }, set: { store.setLogin($0) }))
                Text(
                    "Closing the dashboard keeps the menu-bar monitor running. Use Quit Pulse to stop collection."
                ).font(.caption).foregroundStyle(.secondary)
            }
            Section("History & privacy") {
                LabeledContent("Retention", value: "24 hours")
                Text(
                    "History uses 5-second bins for the last 15 minutes and minute bins for older readings, preserving extrema and covered time. Missing readings are excluded. All monitoring data stays on this Mac."
                ).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Export Diagnostics…") {
                        store.saveExport(metrics: [], json: true, diagnostic: true)
                    }
                    Button("Clear Recorded History…", role: .destructive) { confirmingClear = true }
                }
                if let issue = store.historyIssue { Text(issue).foregroundStyle(.orange) }
            }
            Section("Advanced monitoring") {
                Text(
                    "SMC, IORegistry and IOReport are read-only and run as your user. Pulse installs no privileged helper. Only verified readings are offered in the interface. Diagnostics retain unavailable sources and their limitations. Discovery runs at launch and briefly revalidates after wake."
                ).font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).frame(width: 620, height: 750).sheet(isPresented: $customizing) {
            CustomizationView(store: store)
        }
        .confirmationDialog("Clear all recorded sensor history?", isPresented: $confirmingClear) {
            Button("Clear History", role: .destructive) { Task { await store.history.clear() } }
        }
    }
}
