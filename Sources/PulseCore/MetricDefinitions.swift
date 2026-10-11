import Foundation

// Definitions for simple native fields whose collection code does not need a custom formula.
// Hardware-specific or derived providers pass their verified explanation directly.
enum MetricDefinitions {
    static let meanings: [String: String] = [
        "cpu.cores":
            "OS-reported number of logical processors; includes hardware threads on CPUs that expose them.",
        "cpu.performanceCores":
            "Physical performance-tier core count from hw.perflevel0.physicalcpu. Does not assign Mach logical indices to this tier.",
        "cpu.efficiencyCores":
            "Physical efficiency-tier core count from hw.perflevel1.physicalcpu. Does not assign Mach logical indices to this tier.",
        "hardware.model": "Hardware model identifier from hw.model; no serial number is collected.",
        "hardware.chip": "Processor brand string from machdep.cpu.brand_string.",
        "hardware.os": "Operating-system version string reported by ProcessInfo.",
        "hardware.uptime": "OS system uptime in seconds; this is not Pulse's session duration.",
        "hardware.powerMode":
            "OS Low Power Mode flag. Standard means the flag is off and does not assert a private High Power Mode state.",
        "memory.pressure":
            "Kernel-reported memorystatus pressure classification: 1 Normal, 2 Warning, 4 Critical. Unknown classifications keep their raw level; not inferred from free RAM.",
        "memory.swapTotal":
            "Kernel-reported currently allocated swap bytes from vm.swapusage; not physical RAM or a fixed maximum.",
        "memory.swapUsed":
            "Kernel-reported used swap bytes from vm.swapusage, separate from compressed physical memory.",
        "network.primary":
            "Busiest currently active en interface by upload plus download rate. It is a display selection, not a claim about the routing default; tunnel traffic is not added.",
        "network.upload":
            "Sent-byte counter delta / measured monotonic seconds on the selected busiest active en interface; first/reset/gap intervals have no rate.",
        "wifi.signal":
            "CoreWLAN received signal strength (RSSI), in dBm. This is radio signal strength, not application throughput.",
        "wifi.noise": "CoreWLAN noise measurement in dBm; driver-reported radio measurement.",
        "wifi.state":
            "CoreWLAN interface power and positive transmit-link-rate observation. A positive link rate is treated as associated; not an internet-connectivity test.",
        "battery.percent":
            "AppleSmartBattery CurrentCapacity / MaxCapacity × 100. Uses the matching firmware capacity scale, separately from raw mAh capacity health.",
        "battery.state":
            "Firmware IsCharging and ExternalConnected flags. Connected but not charging is distinct from charging and battery discharge.",
        "battery.source":
            "Firmware ExternalConnected flag: external power adapter when true, built-in battery otherwise.",
        "battery.voltage":
            "Firmware battery-terminal Voltage in millivolts; distinct from adapter input voltage.",
        "battery.current":
            "Firmware InstantAmperage in signed milliamps, with unsigned two's-complement encodings decoded. Positive means charging; negative means discharge.",
        "battery.cycles":
            "Firmware-reported accumulated battery charge-cycle count; not Pulse session charge events.",
        "battery.designCapacity":
            "BatteryData DesignCapacity in mAh: firmware design capacity used as the denominator of derived health.",
        "battery.fullCapacity":
            "BatteryData FullChargeCapacity in mAh: firmware full-charge capacity used as the numerator of derived health.",
        "battery.nominalCapacity":
            "BatteryData NominalChargeCapacity in mAh. Kept as the named firmware field; not substituted for full-charge or remaining capacity.",
        "battery.remainingCapacity":
            "BatteryData RemainingCapacity in mAh: reported remaining charge, separate from capacity health.",
        "battery.time":
            "Firmware estimate to full/empty. Zero, missing and 65535 sentinel values are unavailable; estimates vary with workload.",
        "power.adapter":
            "Reported or negotiated adapter watt capacity; not instantaneous power consumption.",
        "storage.write":
            "Sum of block-driver write-byte deltas / measured monotonic seconds, excluding known virtual/image interconnects. Shared APFS volumes are not added.",
        "storage.smart":
            "Availability of a successful read-only NVMe SMART health-log call; individual health and lifetime fields are shown separately.",
        "thermals.hid":
            "Count of readable vendor temperature HID services in the discovery pass; may overlap SMC physical locations and is not a unique physical-sensor count.",
        "fans.count":
            "Successfully decoded SMC FNum installed-fan count. A valid zero confirms no fans; an unreadable key does not.",
    ]

    static func meaning(id: String, name: String, supplied: String, limitation: String) -> String {
        if !supplied.isEmpty { return supplied }
        if let known = meanings[id] { return known }
        if !limitation.isEmpty { return limitation }
        if id.hasPrefix("devices.battery.") {
            return
                "Connected HID device's reported BatteryPercent, validated to 0–100%; other battery-health fields are not inferred."
        }
        return "Provider-reported \(name). No additional physical scope is verified for this field."
    }
}
