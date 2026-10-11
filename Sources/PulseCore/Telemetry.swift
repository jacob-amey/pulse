import Foundation
import Darwin
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import CoreWLAN
import HardwareBridge

public func sysctlString(_ key: String) -> String {
    var size = 0
    guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return "Unknown" }
    var data = [CChar](repeating: 0, count: size)
    guard sysctlbyname(key, &data, &size, nil, 0) == 0 else { return "Unknown" }
    return String(cString: data)
}
public func sysctlInt(_ key: String) -> Int64? {
    var size = 0
    guard sysctlbyname(key, nil, &size, nil, 0) == 0 else { return nil }
    if size == 4 {
        var v: Int32 = 0
        return sysctlbyname(key, &v, &size, nil, 0) == 0 ? Int64(v) : nil
    }
    if size == 8 {
        var v: Int64 = 0
        return sysctlbyname(key, &v, &size, nil, 0) == 0 ? v : nil
    }
    return nil
}
private func bridgeRows(_ array: CFArray?) -> [[String: Any]] { array as? [[String: Any]] ?? [] }
private func services(_ name: String, keys: [String]? = nil) -> [(io_object_t, [String: Any])] {
    var it: io_iterator_t = 0
    guard
        IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(name), &it)
            == KERN_SUCCESS
    else { return [] }
    defer { IOObjectRelease(it) }
    var items: [(io_object_t, [String: Any])] = []
    while true {
        let entry = IOIteratorNext(it)
        if entry == 0 { break }
        if let keys {
            var selected: [String: Any] = [:]
            for key in keys {
                if let value = IORegistryEntryCreateCFProperty(
                    entry, key as CFString, kCFAllocatorDefault, 0)
                {
                    selected[key] = value.takeRetainedValue()
                }
            }
            items.append((entry, selected))
        } else {
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0)
                == KERN_SUCCESS, let p = props?.takeRetainedValue() as? [String: Any]
            {
                items.append((entry, p))
            } else {
                IOObjectRelease(entry)
            }
        }
    }
    return items
}
private func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
public actor TelemetryCollector {
    private let hostPort = mach_host_self()
    private var smc: UnsafeMutableRawPointer?
    private var report: UnsafeMutableRawPointer?
    private var smcKeys: [[String: Any]] = []
    private var metrics: [String: Metric] = [:]
    private var orderedMetricIDs: [String] = []
    private var previousCPU: [UInt32]?
    private var rates = RateTracker()
    private var energy: [String: EnergyIntegrator] = [:]
    private var previousTime: Double?
    private var slowTime: Double = -100
    private var processTime: Double = -100
    private var hidTime: Double = -100
    private var smcTime: Double = -100
    private var topologyTime: Double = -100
    private var processRows: [ProcessReading] = []
    private var processesSampledAt: Date?
    private var volumeRows: [VolumeReading] = []
    private var containers: [APFSContainerReading] = []
    private var zeroEnergy: [String: Int] = [:]
    private var validatedEnergy = Set<String>()
    private var frequencies: [String: [Double]] = [:]
    private var started = false
    private var currentInterval: Double = 1
    private var warmSamples = 0
    private var smcPruned = false
    private var discovery: CapabilityDiscovery?
    public let model = sysctlString("hw.model")
    public let chip = sysctlString("machdep.cpu.brand_string")
    public init() {}
    deinit {
        PulseSMCClose(smc)
        PulseReportClose(report)
        mach_port_deallocate(mach_task_self_, hostPort)
    }
    public func close() {
        discovery?.save(force: true)
        PulseSMCClose(smc)
        smc = nil
        PulseReportClose(report)
        report = nil
    }
    private func configureSMC() {
        if let keys = discovery?.smcKeys, !keys.isEmpty,
            PulseSMCConfigure(smc, keys as CFDictionary) > 0
        {
            smcKeys = bridgeRows(PulseSMCRead(smc))
        } else {
            smcKeys = bridgeRows(PulseSMCDiscover(smc))
            var keys: [String: String] = [:]
            for row in smcKeys {
                if let key = row["key"] as? String, let type = row["type"] as? String {
                    keys[key] = type
                }
            }
            discovery?.setSMCKeys(keys)
        }
    }
    private func put(
        _ id: String, _ name: String, _ category: Category, _ unit: MetricUnit,
        _ value: Double? = nil, text: String? = nil, source: String, derived: Bool = false,
        meaning: String = "", raw: String = "", status: CollectionStatus? = nil,
        freshness: Double = 5, limitation: String = "", permission: String = "None",
        sampleTime: Date? = nil
    ) {
        let valid = value.flatMap { $0.isFinite ? $0 : nil }
        let state = status ?? ((valid != nil || text != nil) ? .live : .unavailable)
        let definition = MetricDefinitions.meaning(
            id: id, name: name, supplied: meaning, limitation: limitation)
        metrics[id] = Metric(
            id, name, category, unit, source: source, value: valid, text: text, derived: derived,
            meaning: definition, applicability: chip + " / " + model, permission: permission,
            rawID: raw, status: state, sampledAt: (state == .live ? sampleTime ?? Date() : nil),
            freshness: max(freshness, currentInterval * 3), limitation: limitation)
    }
    private func missing(
        _ id: String, _ name: String, _ category: Category, _ unit: MetricUnit, source: String,
        reason: String, status: CollectionStatus = .unsupported, permission: String = "None"
    ) {
        if metrics[id] == nil {
            put(
                id, name, category, unit, source: source, meaning: reason, status: status,
                limitation: reason, permission: permission)
        }
    }
    private func start() {
        guard !started else { return }
        started = true
        discovery = CapabilityDiscovery(
            fingerprint: model + "|" + chip + "|" + sysctlString("kern.osversion") + "|providers-2")
        smc = PulseSMCOpen()
        report = PulseReportOpen()
        configureSMC()
        loadFrequencies()
        put(
            "hardware.model", "Mac model", .hardware, .count, text: model, source: "sysctl",
            freshness: 1e12)
        put(
            "hardware.chip", "Processor", .hardware, .count, text: chip, source: "sysctl",
            freshness: 1e12)
        put(
            "hardware.os", "macOS", .hardware, .count,
            text: ProcessInfo.processInfo.operatingSystemVersionString, source: "ProcessInfo",
            freshness: 1e12)
        put(
            "cpu.cores", "Logical cores", .cpu, .count,
            Double(ProcessInfo.processInfo.processorCount), source: "ProcessInfo", freshness: 1e12)
        for (id, key, name) in [
            ("cpu.performanceCores", "hw.perflevel0.physicalcpu", "Performance cores"),
            ("cpu.efficiencyCores", "hw.perflevel1.physicalcpu", "Efficiency cores"),
        ] {
            if let n = sysctlInt(key) {
                put(id, name, .cpu, .count, Double(n), source: "sysctl", raw: key, freshness: 1e12)
            } else {
                missing(
                    id, name, .cpu, .count, source: "sysctl",
                    reason: "Core tier counts are not exposed on this hardware.")
            }
        }
        missing(
            "gpu.vram", "Dedicated VRAM", .gpu, .bytes, source: "Hardware architecture",
            reason: chip.contains("Apple")
                ? "Apple Silicon uses unified memory; dedicated VRAM is not applicable."
                : "Dedicated VRAM is not reported by the selected GPU provider.")
        for (id, name) in [
            ("power.cpu", "CPU power"), ("power.gpu", "GPU power"),
            ("power.ane", "Neural Engine power"), ("power.memory", "Memory power"),
            ("power.package", "Package power"), ("power.wall", "Wall-outlet power"),
        ] {
            missing(
                id, name, .power, .watts, source: "IOReport / SMC",
                reason: id == "power.wall"
                    ? "This Mac does not expose measured wall-outlet consumption."
                    : "No verified counter with this exact scope is available.")
        }
        missing(
            "gpu.frequency", "GPU active frequency", .gpu, .mhz, source: "IOReport / pmgr",
            reason: "No matching validated residency and frequency table.")
        missing(
            "gpu.residency", "GPU active residency", .gpu, .percent, source: "IOReport",
            reason: "No validated GPU performance-state report.")
        missing(
            "gpu.temperature", "GPU sensor average", .gpu, .celsius, source: "SMC",
            reason: "No verified GPU sensor mapping for this hardware.")
        missing(
            "cpu.temperature", "CPU sensor average", .cpu, .celsius, source: "SMC",
            reason: "No verified CPU sensor mapping for this hardware.")
        missing(
            "ane.activity", "Neural Engine activity", .gpu, .percent,
            source: "IOReport / IORegistry",
            reason:
                "An activity counter with a verified denominator is not exposed; power is shown separately when valid."
        )
        missing(
            "wifi.ssid", "Wi-Fi network name", .network, .count, source: "CoreWLAN",
            reason:
                "Network names require Location access on recent macOS. Pulse does not request it because signal and link telemetry work without it.",
            status: .permission,
            permission: "Location access for SSID; Pulse does not request this optional access.")
        missing(
            "advanced.powermetrics", "Apple privileged sampler", .hardware, .count,
            source: "Apple powermetrics",
            reason:
                "Apple’s sampler requires administrator access. Pulse ships no privileged helper, so this source is excluded. Its sampler formats and additional readings could not be validated with the available standard-user access. Native monitoring continues independently.",
            status: .blocked,
            permission:
                "Administrator access through an authenticated optional helper; no helper is installed."
        )
        missing(
            "storage.smart", "SMART / NVMe health", .storage, .count,
            source: "NVMe SMART interface",
            reason:
                "No readable NVMe SMART interface discovered; external USB bridges often do not pass through SMART."
        )
        missing(
            "thermals.hid", "HID temperature sensors", .thermals, .count,
            source: "IOHIDEventSystemClient",
            reason: "No readable vendor temperature HID services on this Mac.")
        missing(
            "battery.temperature", "Battery temperature", .power, .celsius,
            source: "SMC / AppleSmartBattery",
            reason: "A battery temperature key with verified units is not exposed.")
        missing(
            "devices.battery", "Connected-device batteries", .power, .percent,
            source: "IORegistry HID",
            reason:
                "No connected device exposes a battery percentage through the read-only HID registry."
        )
    }
    public func resetAfterWake() {
        rates.reset()
        previousCPU = nil
        previousTime = nil
        processTime = -100
        slowTime = -100
        smcTime = -100
        hidTime = -100
        topologyTime = -100
        warmSamples = 0
        smcPruned = false
        discovery?.invalidateFreshness()
        for id in energy.keys { _ = energy[id]?.add(watts: nil, time: 0) }
        PulseReportClose(report)
        report = PulseReportOpen()
        PulseSMCClose(smc)
        smc = PulseSMCOpen()
        configureSMC()
        for id in metrics.keys
        where metrics[id]?.status == .live && (metrics[id]?.freshness ?? 0) < 1e10 {
            metrics[id]?.status = .collecting
            metrics[id]?.value = nil
            metrics[id]?.text = nil
        }
    }
    public func mountedDevicesChanged() {
        slowTime = -100
        topologyTime = -100
    }
    public func sample(includeProcesses: Bool = true, interval: Double = 1) -> Snapshot {
        let begin = ProcessInfo.processInfo.systemUptime
        currentInterval = interval
        start()
        let now = ProcessInfo.processInfo.systemUptime
        if warmSamples < 6 {
            put(
                "hardware.model", "Mac model", .hardware, .count, text: sysctlString("hw.model"),
                source: "sysctl", freshness: 1e12)
            put(
                "hardware.chip", "Processor", .hardware, .count,
                text: sysctlString("machdep.cpu.brand_string"), source: "sysctl", freshness: 1e12)
            put(
                "hardware.os", "macOS", .hardware, .count,
                text: ProcessInfo.processInfo.operatingSystemVersionString, source: "ProcessInfo",
                freshness: 1e12)
            put(
                "cpu.cores", "Logical cores", .cpu, .count,
                Double(ProcessInfo.processInfo.processorCount), source: "ProcessInfo",
                freshness: 1e12)
            for (id, key, name) in [
                ("cpu.performanceCores", "hw.perflevel0.physicalcpu", "Performance cores"),
                ("cpu.efficiencyCores", "hw.perflevel1.physicalcpu", "Efficiency cores"),
            ] {
                if let n = sysctlInt(key) {
                    put(
                        id, name, .cpu, .count, Double(n), source: "sysctl", raw: key,
                        freshness: 1e12)
                }
            }
        }
        let elapsed = previousTime.map { now - $0 }
        previousTime = now
        collectCPU()
        collectMemory(now: now, maximumGap: max(3, interval * 3))
        collectGPU()
        let interfaces = collectNetwork(now: now, maximumGap: max(3, interval * 3))
        collectReports(elapsed: elapsed, maximumGap: max(3, interval * 3))
        if now - smcTime >= max(2, interval) - 0.02 {
            collectSMC()
            smcTime = now
        }
        if now - hidTime >= (warmSamples < 6 ? 2 : 60) {
            collectHID()
            hidTime = now
        }
        if now - slowTime >= (warmSamples < 6 ? 2 : 15) {
            collectBattery(now: now)
            collectCapacity()
            collectWiFi()
            collectDevices()
            slowTime = now
        }
        collectDisk(now: ProcessInfo.processInfo.systemUptime, maximumGap: max(3, interval * 3))
        if now - topologyTime >= (warmSamples < 6 ? 2 : 60) {
            collectSMART()
            collectTopology()
            topologyTime = now
        }
        if includeProcesses && now - processTime >= max(2, interval) - 0.02 {
            collectProcesses(
                now: ProcessInfo.processInfo.systemUptime, maximumGap: max(12, interval * 4))
            processTime = now
        }
        warmSamples += 1
        let thermal = ProcessInfo.processInfo.thermalState
        let thermalText: String
        switch thermal {
        case .nominal: thermalText = "Nominal"
        case .fair: thermalText = "Fair"
        case .serious: thermalText = "Serious"
        case .critical: thermalText = "Critical"
        @unknown default: thermalText = "Unknown"
        }
        put(
            "thermals.state", "macOS thermal state", .thermals, .count, text: thermalText,
            source: "ProcessInfo",
            meaning: "Operating-system thermal pressure classification, not a chip temperature.",
            freshness: interval * 3)
        put(
            "hardware.powerMode", "Power mode", .hardware, .count,
            text: ProcessInfo.processInfo.isLowPowerModeEnabled ? "Low Power Mode" : "Standard",
            source: "ProcessInfo", freshness: interval * 3)
        if metrics.count > 4096 {
            let keep = metrics.values.sorted {
                ($0.sampledAt ?? .distantPast) > ($1.sampledAt ?? .distantPast)
            }.prefix(4096)
            metrics = Dictionary(uniqueKeysWithValues: keep.map { ($0.id, $0) })
            orderedMetricIDs = []
        }
        if rates.previous.count > 8192 {
            rates.previous = rates.previous.filter { now - $0.value.1 < 300 }
        }
        if orderedMetricIDs.count != metrics.count {
            orderedMetricIDs = metrics.values.sorted {
                $0.category.rawValue == $1.category.rawValue
                    ? $0.name.localizedStandardCompare($1.name) == .orderedAscending
                    : $0.category.rawValue < $1.category.rawValue
            }.map(\.id)
        }
        var snapshot = Snapshot()
        snapshot.date = Date()
        snapshot.samplingInterval = interval
        snapshot.processDemand = includeProcesses
        snapshot.metrics =
            discovery?.observe(orderedMetricIDs.compactMap { metrics[$0] }, at: snapshot.date) ?? []
        snapshot.supportedIDs = discovery?.supportedIDs ?? []
        if warmSamples >= 6 && !smcPruned {
            let keys = Set(
                snapshot.metrics.filter {
                    snapshot.supportedIDs.contains($0.id) && $0.source.hasPrefix("SMC")
                        && $0.status == .live
                }.map { String($0.rawID.prefix(4)) })
            let candidates = discovery?.smcKeys ?? [:],
                verified = candidates.filter { keys.contains($0.key) }
            if !verified.isEmpty { _ = PulseSMCConfigure(smc, verified as CFDictionary) }
            smcPruned = true
        }
        discovery?.save()
        snapshot.processes = includeProcesses ? processRows : []
        snapshot.processesSampledAt = includeProcesses ? processesSampledAt : nil
        snapshot.volumes = volumeRows
        snapshot.interfaces = interfaces
        snapshot.containers = containers
        snapshot.collectionMilliseconds = (ProcessInfo.processInfo.systemUptime - begin) * 1000
        return snapshot
    }
    private func collectCPU() {
        var cpuCount: natural_t = 0, count: mach_msg_type_number_t = 0
        var pointer: processor_info_array_t?
        let result = host_processor_info(
            hostPort, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &pointer, &count)
        if result == KERN_SUCCESS, let pointer {
            let current = Array(UnsafeBufferPointer(start: pointer, count: Int(count))).map {
                UInt32(bitPattern: $0)
            }
            defer {
                vm_deallocate(
                    mach_task_self_, vm_address_t(UInt(bitPattern: pointer)),
                    vm_size_t(Int(count) * MemoryLayout<integer_t>.size))
            }
            if let old = previousCPU, old.count == current.count {
                var user: Double = 0, system: Double = 0, idle: Double = 0, total: Double = 0
                for core in 0..<Int(cpuCount) {
                    let offset = core * Int(CPU_STATE_MAX)
                    let u = Double(
                        current[offset + Int(CPU_STATE_USER)] &- old[offset + Int(CPU_STATE_USER)])
                    let s = Double(
                        current[offset + Int(CPU_STATE_SYSTEM)]
                            &- old[offset + Int(CPU_STATE_SYSTEM)])
                    let i = Double(
                        current[offset + Int(CPU_STATE_IDLE)] &- old[offset + Int(CPU_STATE_IDLE)])
                    let n = Double(
                        current[offset + Int(CPU_STATE_NICE)] &- old[offset + Int(CPU_STATE_NICE)])
                    let t = u + s + i + n
                    user += u + n
                    system += s
                    idle += i
                    total += t
                    put(
                        "cpu.core.\(core)", "Logical core \(core+1)", .cpu, .percent,
                        t > 0 ? min(100, (u + s + n) / t * 100) : nil,
                        source: "Mach host_processor_info", derived: true,
                        meaning:
                            "Busy ticks / all ticks for logical processor index \(core). Mach indices are not assigned an unverified P/E tier.",
                        raw: "CPU\(core)", status: t > 0 ? .live : .collecting)
                }
                for (id, name, numerator) in [
                    ("cpu.utilization", "CPU utilization", user + system),
                    ("cpu.user", "User", user), ("cpu.system", "System", system),
                    ("cpu.idle", "Idle", idle),
                ] {
                    put(
                        id, name, .cpu, .percent, total > 0 ? numerator / total * 100 : nil,
                        source: "Mach host_processor_info", derived: true,
                        meaning:
                            "Share of ticks across all logical processors. Whole-system scale is 0–100%.",
                        status: total > 0 ? .live : .collecting)
                }
            } else {
                for (id, name) in [
                    ("cpu.utilization", "CPU utilization"), ("cpu.user", "User"),
                    ("cpu.system", "System"), ("cpu.idle", "Idle"),
                ] {
                    put(
                        id, name, .cpu, .percent, source: "Mach host_processor_info",
                        status: .collecting)
                }
            }
            previousCPU = current
        } else {
            put(
                "cpu.utilization", "CPU utilization", .cpu, .percent, source: "Mach",
                status: .unavailable)
        }
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 {
            for (i, minutes) in [1, 5, 15].enumerated() {
                put(
                    "cpu.load.\(minutes)", "Load average · \(minutes) min", .cpu, .count, loads[i],
                    source: "getloadavg",
                    meaning:
                        "Average runnable / uninterruptible tasks; not a utilization percentage.")
            }
        }
        put(
            "hardware.uptime", "Uptime", .hardware, .seconds, ProcessInfo.processInfo.systemUptime,
            source: "ProcessInfo")
        var limits: Unmanaged<CFDictionary>?
        if IOPMCopyCPUPowerStatus(&limits) == kIOReturnSuccess,
            let values = limits?.takeRetainedValue() as? [String: Any]
        {
            for (key, id, name) in [
                ("CPU_Speed_Limit", "cpu.speedLimit", "CPU speed limit"),
                ("CPU_Scheduler_Limit", "cpu.schedulerLimit", "CPU scheduler limit"),
            ] {
                if let v = number(values[key]) {
                    put(
                        id, name, .cpu, .percent, v, source: "IOPMCopyCPUPowerStatus",
                        meaning: "macOS-reported limit; 100% means no limit.", raw: key)
                }
            }
        } else {
            missing(
                "cpu.speedLimit", "CPU performance limits", .cpu, .percent,
                source: "IOPMCopyCPUPowerStatus",
                reason: "macOS does not publish numerical CPU performance limits on this hardware.")
        }
    }
    private func collectMemory(now: Double, maximumGap: Double) {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(hostPort, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            put(
                "memory.used", "Used memory", .memory, .bytes, source: "Mach VM",
                status: .unavailable)
            return
        }
        let page = Double(vm_kernel_page_size),
            total = Double(ProcessInfo.processInfo.physicalMemory)
        let active = Double(vm.active_count) * page, inactive = Double(vm.inactive_count) * page,
            wired = Double(vm.wire_count) * page,
            compressed = Double(vm.compressor_page_count) * page,
            cached = Double(vm.external_page_count + vm.purgeable_count) * page
        let used = max(0, min(total, active + inactive + wired + compressed - cached))
        for (id, name, value) in [
            ("memory.total", "Physical RAM", total), ("memory.used", "Used memory", used),
            ("memory.available", "Available memory (derived)", total - used),
            ("memory.active", "Active", active), ("memory.inactive", "Inactive", inactive),
            ("memory.wired", "Wired", wired),
            ("memory.compressed", "Compressed physical storage", compressed),
            ("memory.cached", "Cached / purgeable", cached),
            ("memory.free", "Free pages", Double(vm.free_count) * page),
        ] {
            put(
                id, name, .memory, .bytes, value, source: "Mach host_statistics64",
                derived: ["memory.used", "memory.available", "memory.cached"].contains(id),
                meaning:
                    "Used = active + inactive + wired + compressor physical pages − external file pages − purgeable pages, clipped to RAM. Available = RAM − used, a reclaimability approximation. Active/inactive overlap cached; do not sum all displayed categories."
            )
        }
        put(
            "memory.percent", "Memory used", .memory, .percent, used / total * 100,
            source: "Mach VM", derived: true, meaning: "Derived used memory / physical RAM.")
        if let level = sysctlInt("kern.memorystatus_vm_pressure_level") {
            put(
                "memory.pressure", "Reported memory pressure", .memory, .count,
                text: level == 1
                    ? "Normal"
                    : level == 2 ? "Warning" : level == 4 ? "Critical" : "Level \(level)",
                source: "sysctl", raw: "kern.memorystatus_vm_pressure_level")
        } else {
            missing(
                "memory.pressure", "Reported memory pressure", .memory, .count, source: "sysctl",
                reason: "The kernel pressure level is not exposed.")
        }
        var swap = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 {
            put(
                "memory.swapUsed", "Swap used", .memory, .bytes, Double(swap.xsu_used),
                source: "sysctl vm.swapusage")
            put(
                "memory.swapTotal", "Swap allocated", .memory, .bytes, Double(swap.xsu_total),
                source: "sysctl vm.swapusage")
        }
        for (id, name, counter) in [
            ("memory.pageIn", "Page-ins", Double(vm.pageins)),
            ("memory.pageOut", "Page-outs", Double(vm.pageouts)),
            ("memory.swapIn", "Swap-ins", Double(vm.swapins)),
            ("memory.swapOut", "Swap-outs", Double(vm.swapouts)),
            ("memory.compressions", "Compressions", Double(vm.compressions)),
            ("memory.decompressions", "Decompressions", Double(vm.decompressions)),
        ] {
            let value = rates.rate(id: id, counter: counter, time: now, maximumGap: maximumGap)
            put(
                id, name, .memory, .operations, value, source: "Mach VM counters", derived: true,
                meaning:
                    "Kernel page-event counter delta / measured monotonic seconds; not bytes/s.",
                status: value == nil ? .collecting : .live)
        }
    }
    private func collectGPU() {
        let entries = services("IOAccelerator", keys: ["PerformanceStatistics"])
        defer { entries.forEach { IOObjectRelease($0.0) } }
        var found = false
        for (index, entry) in entries.enumerated() {
            guard let stats = entry.1["PerformanceStatistics"] as? [String: Any] else { continue }
            found = true
            let prefix = index == 0 ? "gpu" : "gpu.\(index)"
            for (key, id, name, unit) in [
                ("Device Utilization %", "utilization", "GPU utilization", MetricUnit.percent),
                ("Renderer Utilization %", "renderer", "Renderer utilization", .percent),
                ("Tiler Utilization %", "tiler", "Tiler utilization", .percent),
                ("In use system memory", "memoryUsed", "GPU shared memory in use", .bytes),
                ("Alloc system memory", "memoryAllocated", "GPU shared memory allocated", .bytes),
            ] {
                if let v = number(stats[key]), v >= 0, (unit != .percent || v <= 100) {
                    put(
                        prefix + "." + id, name, .gpu, unit, v, source: "IORegistry IOAccelerator",
                        meaning: unit == .bytes
                            ? "Driver-reported system/unified-memory allocation; overlaps system RAM. Not dedicated VRAM."
                            : "Driver-reported activity; averaging window is owned by the driver and may differ from Pulse's interval.",
                        raw: key,
                        limitation:
                            "Undocumented driver property; independently validated on this Mac.")
                }
            }
        }
        if !found {
            put(
                "gpu.utilization", "GPU utilization", .gpu, .percent, source: "IORegistry",
                status: .unsupported,
                limitation: "No readable IOAccelerator performance dictionary.")
        }
    }
    private func collectNetwork(now: Double, maximumGap: Double) -> [InterfaceReading] {
        var readings: [InterfaceReading] = []
        for row in bridgeRows(PulseNetwork()) {
            guard let name = row["name"] as? String, let rx = number(row["rx"]),
                let tx = number(row["tx"]), row["loopback"] as? Bool != true
            else { continue }
            let up = row["up"] as? Bool ?? false
            let identity = "\(name).\(row["index"] ?? "")"
            let down = rates.rate(
                id: "net.rx." + identity, counter: rx, time: now, maximumGap: maximumGap)
            let upload = rates.rate(
                id: "net.tx." + identity, counter: tx, time: now, maximumGap: maximumGap)
            readings.append(
                InterfaceReading(
                    name: name, up: up, addresses: row["addresses"] as? [String] ?? [],
                    received: rx, sent: tx, download: up ? down : nil, upload: up ? upload : nil))
            for (id, label, value, unit) in [
                ("download", "Download", up ? down : nil, MetricUnit.bytesPerSecond),
                ("upload", "Upload", up ? upload : nil, .bytesPerSecond),
                ("received", "Received since interface reset", Optional(rx), .bytes),
                ("sent", "Sent since interface reset", Optional(tx), .bytes),
            ] {
                put(
                    "network.\(name).\(id)", "\(name) · \(label)", .network, unit, value,
                    source: "getifaddrs AF_LINK", derived: unit == .bytesPerSecond,
                    meaning:
                        "Per-interface counter. VPN/tunnel and physical interfaces can carry the same traffic; do not sum them.",
                    raw: name,
                    status: unit == .bytesPerSecond && value == nil
                        ? (up ? .collecting : .unavailable) : nil, freshness: maximumGap)
            }
        }
        let preferred = readings.filter { $0.up && $0.name.hasPrefix("en") }.sorted {
            ($0.download ?? 0) + ($0.upload ?? 0) > ($1.download ?? 0) + ($1.upload ?? 0)
        }.first
        put(
            "network.download", "Primary interface download", .network, .bytesPerSecond,
            preferred?.download, source: "getifaddrs", derived: true,
            meaning: "Traffic on the busiest active en interface; interface shown below.",
            status: preferred?.download == nil ? .collecting : .live, freshness: maximumGap)
        put(
            "network.upload", "Primary interface upload", .network, .bytesPerSecond,
            preferred?.upload, source: "getifaddrs", derived: true,
            status: preferred?.upload == nil ? .collecting : .live, freshness: maximumGap)
        put(
            "network.primary", "Primary monitored interface", .network, .count,
            text: preferred?.name ?? "No active physical interface", source: "getifaddrs",
            freshness: maximumGap)
        return readings.sorted { $0.name < $1.name }
    }
    private func loadFrequencies() {
        // Verified M1–M3 pmgr voltage/frequency pairs are little endian Hz. Other generations fail closed.
        guard chip.contains("M1") || chip.contains("M2") || chip.contains("M3") else { return }
        let entries = services("AppleARMIODevice")
        defer { entries.forEach { IOObjectRelease($0.0) } }
        for (entry, props) in entries {
            var name = [CChar](repeating: 0, count: 128)
            IORegistryEntryGetName(entry, &name)
            guard String(cString: name) == "pmgr" else { continue }
            for (id, key) in [
                ("ECPU", "voltage-states1-sram"), ("PCPU", "voltage-states5-sram"),
                ("GPU", "voltage-states9"),
            ] {
                guard let data = props[key] as? Data, data.count % 8 == 0 else { continue }
                let bytes = [UInt8](data)
                var values: [Double] = []
                for i in stride(from: 0, to: bytes.count, by: 8) {
                    let hz =
                        UInt32(bytes[i]) | UInt32(bytes[i + 1]) << 8 | UInt32(bytes[i + 2]) << 16
                        | UInt32(bytes[i + 3]) << 24
                    let mhz = Double(hz) / 1e6
                    if mhz > 0 && mhz < 10000 { values.append(mhz) }
                }
                frequencies[id] = values
            }
        }
    }
    private func collectReports(elapsed: Double?, maximumGap: Double) {
        let rows = bridgeRows(PulseReportRead(report))
        guard let dt = elapsed, dt > 0, dt <= maximumGap else { return }
        for row in rows {
            guard let name = row["name"] as? String, let group = row["group"] as? String else {
                continue
            }
            if (group == "Energy Model" || group == "CLPC"), let raw = number(row["energy"]),
                let unit = row["unit"] as? String
            {
                let factor: Double
                switch unit.trimmingCharacters(in: .whitespaces) {
                case "mJ": factor = 1e3
                case "uJ": factor = 1e6
                case "nJ": factor = 1e9
                default: continue
                }
                let sampleSeconds = number(row["seconds"]) ?? dt
                guard sampleSeconds > 0, sampleSeconds <= maximumGap else { continue }
                var id: String
                let label: String
                if name.hasSuffix("CPU Energy") {
                    id = "power.cpu"
                    label = "CPU power"
                } else if name == "GPU Energy" {
                    id = "power.gpu"
                    label = "GPU power"
                } else if name.hasPrefix("ANE") {
                    id = group == "CLPC" ? "power.ane" : "power.ane." + name
                    label = group == "CLPC" ? "Neural Engine power" : "Neural Engine · " + name
                } else if name.hasPrefix("DRAM") {
                    id = "power.memory." + name
                    label = "Memory · " + name
                } else {
                    continue
                }
                if group == "Energy Model" && (name == "GPU Energy" || name == "CPU Energy") {
                    id += ".legacy"
                }
                if group == "Energy Model",
                    ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27,
                    name != "GPU Energy"
                {
                    put(
                        id, label, .power, .watts, source: "IOReport Energy Model",
                        raw: group + " / " + name, status: .stale, freshness: maximumGap,
                        limitation:
                            "Legacy CPU/DRAM/ANE counters on macOS 27 can freeze and emit transient discontinuities. They are excluded from power and energy calculations. Verified CLPC components are shown separately."
                    )
                    continue
                }
                let counterIdentity = group + "." + name
                if raw > 0 {
                    validatedEnergy.insert(counterIdentity)
                    zeroEnergy[counterIdentity] = 0
                } else {
                    zeroEnergy[counterIdentity, default: 0] += 1
                }
                let valid =
                    raw >= 0
                    && (validatedEnergy.contains(counterIdentity)
                        || (group == "CLPC" && name == "ANE"))
                    && (group == "CLPC" || zeroEnergy[counterIdentity, default: 0] < 30)
                put(
                    id, label, .power, .watts, valid ? raw / factor / sampleSeconds : nil,
                    source: "IOReport " + group, derived: true,
                    meaning:
                        "Reported energy delta / monotonic elapsed seconds. Scope is the named energy model component. Not wall-outlet or package consumption.",
                    raw: group + " / " + name,
                    status: valid
                        ? .live
                        : (zeroEnergy[counterIdentity, default: 0] > 10 ? .stale : .collecting),
                    freshness: maximumGap,
                    limitation: group == "CLPC"
                        ? "Undocumented energy model, enabled only for macOS build 26A434 and AppleT6020CLPC using macmon’s traced IDs. Model estimates are not externally calibrated wattmeter readings."
                        : "Legacy counters can freeze on macOS 27. Unproven zero counters are excluded; extended unchanged counters become stale."
                )
                if valid {
                    var integrator = energy[id] ?? EnergyIntegrator()
                    let wh = integrator.add(
                        watts: raw / factor / sampleSeconds,
                        time: ProcessInfo.processInfo.systemUptime, maximumGap: maximumGap)
                    energy[id] = integrator
                    put(
                        id + ".energy", label + " · session energy", .power, .wattHours, wh,
                        source: "Pulse integration", derived: true,
                        meaning:
                            "Trapezoidal integral of consecutive valid power samples in this app session. Gaps are excluded; no energy is estimated during sleep."
                    )
                } else if var e = energy[id] {
                    _ = e.add(watts: nil, time: 0)
                    energy[id] = e
                }
            }
            if let states = row["states"] as? [[String: Any]], !states.isEmpty {
                let values = states.compactMap { r -> (String, Double)? in
                    guard let n = r["name"] as? String, let v = number(r["residency"]), v >= 0
                    else { return nil }
                    return (n, v)
                }
                let total = values.reduce(0) { $0 + $1.1 }
                let active = values.filter { !["IDLE", "DOWN", "OFF"].contains($0.0) }
                let busy = active.reduce(0) { $0 + $1.1 }
                guard total > 0 else { continue }
                let type =
                    (name.contains("ECPU") || name.hasPrefix("ECPM"))
                    ? "ECPU"
                    : (name.contains("PCPU") || name.hasPrefix("PCPM"))
                        ? "PCPU" : group == "GPU Stats" ? "GPU" : ""
                guard !type.isEmpty else { continue }
                let category: Category = type == "GPU" ? .gpu : .cpu
                let id = type == "GPU" ? "gpu.residency" : "cpu.residency." + name
                put(
                    id, type == "GPU" ? "GPU active residency" : name + " active residency",
                    category, .percent, busy / total * 100, source: "IOReport performance states",
                    derived: true,
                    meaning:
                        "Time in active hardware states / all reported states. Residency differs from scheduler utilization.",
                    raw: name, freshness: maximumGap)
                if let table = frequencies[type] {
                    let reserved = type == "GPU" && name == "GPUPH" && chip.contains("M2")
                    let freq = ResidencyFrequency.weighted(
                        states: active, frequencies: table, allowReservedGPUStates: reserved)
                    put(
                        type == "GPU" ? "gpu.frequency" : "cpu.frequency." + name,
                        type == "GPU" ? "GPU active frequency" : name + " active frequency",
                        category, .mhz, freq, source: "IOReport + pmgr", derived: true,
                        meaning:
                            "Residency-weighted frequency during active states, excluding idle. State count must match the pmgr frequency table; verified M2 GPUPH reserved trailing states are accepted only while their residency is zero.",
                        raw: name,
                        status: freq != nil ? .live : (busy == 0 ? .collecting : .unavailable),
                        freshness: maximumGap,
                        limitation: freq == nil
                            ? "The hardware is idle or its active-state mapping cannot be validated for this sample."
                            : "")
                }
            }
        }
    }
    private func collectSMC() {
        var cpu: [Double] = [], gpu: [Double] = []
        let m2 = chip.contains("M2")
        let cpuKeys: Set<String> = [
            "Tp1h", "Tp1t", "Tp1p", "Tp1l", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f",
            "Tp0j",
        ]
        let gpuKeys: Set<String> = ["Tg0f", "Tg0j"]
        for row in bridgeRows(PulseSMCRead(smc)) {
            guard let key = row["key"] as? String else { continue }
            let value = number(row["value"]), type = row["type"] as? String ?? ""
            if key.hasPrefix("T") {
                let valid = value.flatMap { ($0 >= 10 && $0 < 150) ? $0 : nil }
                let knownCPU = m2 && cpuKeys.contains(key), knownGPU = m2 && gpuKeys.contains(key)
                if key == "TB0T", let temp = valid {
                    put(
                        "battery.temperature", "Battery sensor · TB0T", .power, .celsius, temp,
                        source: "SMC",
                        meaning:
                            "TB0T battery sensor, locally consistent with named HID gas-gauge battery sensors. Celsius flt decoding.",
                        raw: key + " / " + type, freshness: 10)
                }
                let label =
                    knownCPU
                    ? "CPU sensor · " + key
                    : knownGPU ? "GPU sensor · " + key : "Other sensor · " + key
                put(
                    "smc." + key, label, .thermals, .celsius, valid, source: "SMC",
                    meaning: knownCPU || knownGPU
                        ? "M2 sensor family mapping cross-checked with Stats; numeric Celsius decoded from \(type). Sensor is not necessarily the chip hotspot."
                        : "Temperature-like SMC key with validated numeric type and plausible Celsius reading. Physical location is unverified; shown under Other sensors.",
                    raw: key + " / " + type, freshness: 10,
                    limitation:
                        "Undocumented read-only SMC interface. Zero, missing, and readings below 10°C or above 150°C are excluded as invalid for this indoor Mac. These bounds are decoding sanity checks, not safe-temperature thresholds."
                )
                if let v = valid {
                    if knownCPU { cpu.append(v) }
                    if knownGPU { gpu.append(v) }
                }
            } else if key == "FNum" {
                put(
                    "fans.count", "Installed fans", .thermals, .count, value,
                    text: value == 0 ? "No fans installed" : nil, source: "SMC", raw: key,
                    freshness: 10)
            } else if key.hasPrefix("F"), key.count == 4 {
                let fan = String(key.dropFirst().prefix(1)), suffix = String(key.suffix(2))
                let labels = [
                    "Ac": "speed", "Mn": "minimum", "Mx": "maximum", "md": "mode", "Md": "mode",
                ]
                guard let label = labels[suffix] else { continue }
                let mode = suffix == "md" || suffix == "Md"
                let text =
                    mode
                    ? value.map {
                        $0 == 0 || $0 == 3
                            ? "Automatic" : $0 == 1 ? "Forced" : "Reported mode \(Int($0))"
                    } : nil
                put(
                    "smc." + key, "Fan \((Int(fan) ?? 0)+1) · " + label, .thermals,
                    mode ? .count : .rpm, mode ? nil : value, text: text, source: "SMC",
                    meaning: mode
                        ? "Hardware-reported mode. Pulse never changes fan operation."
                        : "Hardware-reported revolutions per minute. A successfully decoded zero RPM is valid.",
                    raw: key + " / " + type, freshness: 10)
            } else if key == "PSTR" {
                put(
                    "power.systemSMC", "SMC system input estimate", .power, .watts, value,
                    source: "SMC PSTR",
                    meaning:
                        "Firmware system-total power estimate at the scope of PSTR; not measured wall-outlet consumption.",
                    raw: key + " / " + type, freshness: 10,
                    limitation:
                        "Scope cannot be independently calibrated on this Mac; do not use for wall-energy accounting."
                )
            } else if key == "PDTR" {
                put(
                    "power.dcInput", "DC input power", .power, .watts, value, source: "SMC PDTR",
                    meaning:
                        "Mac-side DC input reading, including power available for battery charging. Cross-checked locally against VD0R volts × ID0R amps. Excludes adapter conversion losses and is not wall-outlet consumption.",
                    raw: key + " / " + type, freshness: 10,
                    limitation: "Firmware telemetry, not an external calibrated power meter.")
            } else if key == "VD0R" {
                put(
                    "power.dcVoltage", "DC input voltage", .power, .millivolts,
                    value.map { $0 * 1000 }, source: "SMC VD0R", derived: true,
                    meaning: "Reported input volts × 1,000 for display in mV.",
                    raw: key + " / " + type, freshness: 10)
            } else if key == "ID0R" {
                put(
                    "power.dcCurrent", "DC input current", .power, .milliamps,
                    value.map { $0 * 1000 }, source: "SMC ID0R", derived: true,
                    meaning: "Reported input amps × 1,000 for display in mA.",
                    raw: key + " / " + type, freshness: 10)
            }
        }
        if !cpu.isEmpty {
            put(
                "cpu.temperature", "CPU sensor average", .cpu, .celsius,
                cpu.reduce(0, +) / Double(cpu.count), source: "SMC", derived: true,
                meaning:
                    "Arithmetic mean of available validated M2 CPU sensor-family readings; not a single die or hotspot measurement.",
                freshness: 10)
        }
        if !gpu.isEmpty {
            put(
                "gpu.temperature", "GPU sensor average", .gpu, .celsius,
                gpu.reduce(0, +) / Double(gpu.count), source: "SMC", derived: true,
                meaning: "Arithmetic mean of available validated M2 GPU sensor-family readings.",
                freshness: 10)
        } else if m2 {
            put(
                "gpu.temperature", "GPU sensor average", .gpu, .celsius, source: "SMC",
                status: .unavailable, freshness: 10,
                limitation:
                    "Known M2 GPU sensor keys are present but their current values are missing or outside decoding sanity bounds. Named HID/other SMC sensors are kept separately; no CPU temperature is substituted."
            )
        }
        if smcKeys.isEmpty {
            missing(
                "thermals.smc", "SMC temperatures", .thermals, .celsius, source: "SMC",
                reason:
                    "Read-only SMC discovery failed; HID and battery sources are evaluated separately."
            )
        }
        if let power = metrics["power.dcInput"], power.status == .live, let watts = power.value {
            var integration = energy["dcInput"] ?? EnergyIntegrator()
            let wh = integration.add(
                watts: watts, time: ProcessInfo.processInfo.systemUptime,
                maximumGap: currentInterval * 3 + 5)
            energy["dcInput"] = integration
            put(
                "power.dcEnergy", "DC input · session energy", .power, .wattHours, wh,
                source: "Pulse integration", derived: true,
                meaning:
                    "Trapezoidal integral of consecutive valid Mac-side DC input power. Includes charging energy, excludes sleep/gaps and adapter conversion losses.",
                freshness: 10)
        } else {
            _ = energy["dcInput"]?.add(watts: nil, time: 0)
        }
    }
    private func collectHID() {
        let rows = bridgeRows(PulseHIDRead())
        if !rows.isEmpty {
            put(
                "thermals.hid", "HID temperature sensors", .thermals, .count, Double(rows.count),
                source: "IOHID", freshness: 90)
        }
        for row in rows {
            if let key = row["key"] as? String, let value = number(row["value"]) {
                let identity = String(describing: row["id"] ?? key)
                put(
                    "hid." + identity, key + " · " + identity, .thermals, .celsius, value,
                    source: "IOHID temperature event",
                    meaning:
                        "Vendor-reported named sensor; Celsius temperature event field. Event time is used when supplied by the driver; otherwise freshness refers to the read request.",
                    raw: key + " / " + identity, freshness: 90,
                    sampleTime: number(row["ageSeconds"]).map { Date().addingTimeInterval(-$0) })
            }
        }
    }
    private func collectBattery(now: Double) {
        let entries = services("AppleSmartBattery")
        defer { entries.forEach { IOObjectRelease($0.0) } }
        guard let values = entries.first?.1 else {
            missing(
                "battery.percent", "Battery charge", .power, .percent, source: "AppleSmartBattery",
                reason: "No built-in battery installed.")
            return
        }
        let max = number(values["MaxCapacity"]), current = number(values["CurrentCapacity"])
        if let max, let current, max > 0 {
            put(
                "battery.percent", "Battery charge", .power, .percent, current / max * 100,
                source: "AppleSmartBattery", derived: true, raw: "CurrentCapacity / MaxCapacity",
                freshness: 30)
        }
        let external = values["ExternalConnected"] as? Bool ?? false,
            charging = values["IsCharging"] as? Bool ?? false
        put(
            "battery.state", "Battery state", .power, .count,
            text: charging ? "Charging" : external ? "Connected · not charging" : "Discharging",
            source: "AppleSmartBattery", freshness: 30)
        put(
            "battery.source", "Power source", .power, .count,
            text: external ? "Power adapter" : "Battery", source: "AppleSmartBattery", freshness: 30
        )
        for (key, id, name, unit) in [
            ("CycleCount", "cycles", "Cycle count", MetricUnit.count),
            ("Voltage", "voltage", "Battery voltage", .millivolts),
            ("InstantAmperage", "current", "Battery current (signed)", .milliamps),
        ] {
            if let v = number(values[key]) {
                let signed =
                    key == "InstantAmperage" && v > Double(Int32.max)
                    ? Double(Int32(truncatingIfNeeded: UInt64(v))) : v
                put(
                    "battery." + id, name, .power, unit, signed, source: "AppleSmartBattery",
                    raw: key, freshness: 30)
            }
        }
        if let temp = number(values["Temperature"]), temp > 0 {
            put(
                "battery.temperature", "Battery temperature", .power, .celsius, temp / 100,
                source: "AppleSmartBattery", derived: true,
                meaning: "SMC battery Temperature key reported in hundredths of Celsius.",
                freshness: 30)
        }
        let data = values["BatteryData"] as? [String: Any] ?? [:]
        for (key, id, name) in [
            ("DesignCapacity", "designCapacity", "Design capacity"),
            ("FullChargeCapacity", "fullCapacity", "Full-charge capacity"),
            ("NominalChargeCapacity", "nominalCapacity", "Nominal capacity"),
            ("RemainingCapacity", "remainingCapacity", "Remaining charge"),
        ] {
            if let v = number(data[key]) {
                put(
                    "battery." + id, name, .power, .milliampHours, v,
                    source: "AppleSmartBattery BatteryData", raw: key, freshness: 30)
            }
        }
        if let full = number(data["FullChargeCapacity"]),
            let design = number(data["DesignCapacity"]), design > 0
        {
            put(
                "battery.health", "Capacity health (derived)", .power, .percent,
                full / design * 100, source: "AppleSmartBattery", derived: true,
                meaning:
                    "FullChargeCapacity / DesignCapacity × 100. Differs from macOS's smoothed maximum-capacity estimate.",
                freshness: 30)
        }
        let failures =
            number(values["PermanentFailureStatus"]) ?? number(data["PermanentFailureStatus"])
        put(
            "battery.condition", "Battery failure flags", .power, .count,
            text: failures.map {
                $0 == 0 ? "No permanent failure reported" : "Failure flags \(Int($0))"
            }, source: "AppleSmartBattery",
            meaning:
                "Raw permanent-failure state, when exposed. This is not a substitute for macOS Battery Condition.",
            freshness: 30)
        let minutes = number(values[charging ? "AvgTimeToFull" : "AvgTimeToEmpty"])
        if let minutes, minutes > 0, minutes < 65535 {
            put(
                "battery.time", "Battery time estimate", .power, .seconds, minutes * 60,
                source: "AppleSmartBattery",
                meaning: charging
                    ? "Firmware estimate to full charge."
                    : "Firmware estimate to empty; varies with workload.", freshness: 30)
        } else {
            put(
                "battery.time", "Battery time estimate", .power, .seconds,
                source: "AppleSmartBattery", status: .unavailable, freshness: 30)
        }
        if let adapter = values["AdapterDetails"] as? [String: Any], external,
            let watts = number(adapter["Watts"])
        {
            put(
                "power.adapter", "Adapter reported capacity", .power, .watts, watts,
                source: "AppleSmartBattery AdapterDetails",
                meaning: "Negotiated/reported adapter capacity. Not instantaneous consumption.",
                raw: "Watts", freshness: 30)
        } else {
            put(
                "power.adapter", "Adapter reported capacity", .power, .watts,
                source: "AppleSmartBattery", status: .unavailable)
        }
        if let voltage = metrics["battery.voltage"]?.value,
            let current = metrics["battery.current"]?.value
        {
            let power = voltage * current / 1e6
            put(
                "battery.power", "Battery electrical power (signed)", .power, .watts, power,
                source: "Battery voltage × current", derived: true,
                meaning:
                    "mV × signed mA / 1,000,000. Positive is charging into the battery; negative is battery discharge. Excludes adapter-side system power.",
                freshness: 30)
            let discharge: Double? = external ? nil : Swift.max(0, -power)
            put(
                "battery.discharge", "Battery discharge power", .power, .watts, discharge,
                source: "Battery voltage × current", derived: true,
                meaning: "Only available while on battery. Not wall-outlet power.",
                status: external ? .unavailable : nil, freshness: 30)
            var e = energy["battery"] ?? EnergyIntegrator()
            let wh = e.add(watts: discharge, time: now, maximumGap: 40)
            energy["battery"] = e
            put(
                "battery.energy", "Battery discharge · session energy", .power, .wattHours, wh,
                source: "Pulse integration", derived: true,
                meaning:
                    "Trapezoidal integral of valid battery discharge power; charging, sleep and missing coverage are excluded.",
                freshness: 30)
        }
    }
    private func collectCapacity() {
        volumeRows = bridgeRows(PulseMounts()).compactMap { row in
            guard let path = row["path"] as? String, let device = row["device"] as? String,
                let fs = row["fs"] as? String, let total = number(row["total"]),
                let free = number(row["free"]), let available = number(row["available"])
            else { return nil }
            return VolumeReading(
                path: path, device: device, fileSystem: fs, total: total, free: free,
                available: available)
        }
        if let root = volumeRows.first(where: { $0.path == "/" }), root.total > 0 {
            for (id, name, value, unit) in [
                ("capacity", "Startup shared capacity", root.total, MetricUnit.bytes),
                ("used", "Startup allocated space", root.total - root.free, .bytes),
                ("free", "Startup free space", root.free, .bytes),
                ("available", "Startup available space", root.available, .bytes),
                (
                    "percent", "Storage allocated", (root.total - root.free) / root.total * 100,
                    .percent
                ),
            ] {
                put(
                    "storage." + id, name, .storage, unit, value, source: "statfs",
                    derived: id == "used" || id == "percent",
                    meaning:
                        "Startup filesystem shared APFS capacity. Used = total − free, includes other volumes in the container. Available is f_bavail and excludes some reserves; purgeable-space estimates are not included. Shared capacities are never summed.",
                    freshness: 40)
            }
        }
        let entries = services("IOMedia")
        defer { entries.forEach { IOObjectRelease($0.0) } }
        for (_, props) in entries where props["Whole"] as? Bool == true {
            guard let bsd = props["BSD Name"] as? String, let size = number(props["Size"]) else {
                continue
            }
            let content = props["Content"] as? String ?? ""
            let hint = props["Content Hint"] as? String ?? ""
            put(
                "storage.media." + bsd, "Whole media · " + bsd, .storage, .bytes, size,
                source: "IORegistry IOMedia",
                meaning:
                    "Whole IOMedia size. Content: \(content.isEmpty ? hint:content). Can be physical drive, virtual image, or synthetic APFS media; do not sum sizes.",
                raw: bsd, freshness: 40)
        }
    }
    private func collectDisk(now: Double, maximumGap: Double) {
        let entries = services("IOBlockStorageDriver")
        defer { entries.forEach { IOObjectRelease($0.0) } }
        var readSum: Double = 0, writeSum: Double = 0
        var readValid = 0, writeValid = 0
        for (entry, props) in entries {
            guard let stats = props["Statistics"] as? [String: Any] else { continue }
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS
            else { continue }
            defer { IOObjectRelease(parent) }
            var parentProps: Unmanaged<CFMutableDictionary>?
            IORegistryEntryCreateCFProperties(parent, &parentProps, kCFAllocatorDefault, 0)
            let device = parentProps?.takeRetainedValue() as? [String: Any] ?? [:]
            let protocolInfo = device["Protocol Characteristics"] as? [String: Any] ?? [:]
            let medium = protocolInfo["Physical Interconnect"] as? String ?? ""
            let virtual =
                medium == "Virtual Interface" || medium == "Disk Image"
                || String(describing: device["IOClass"] ?? "").contains("HDIX")
            var registry: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(entry, &registry)
            let identity = String(registry)
            let characteristics = device["Device Characteristics"] as? [String: Any] ?? [:]
            let label = characteristics["Product Name"] as? String ?? "Drive \(identity)"
            for (key, suffix, name, unit) in [
                ("Bytes (Read)", "read", "Read", MetricUnit.bytesPerSecond),
                ("Bytes (Write)", "write", "Write", .bytesPerSecond),
                ("Operations (Read)", "readOps", "Read operations", .operations),
                ("Operations (Write)", "writeOps", "Write operations", .operations),
            ] {
                guard let counter = number(stats[key]) else { continue }
                let rate = rates.rate(
                    id: "disk.\(identity).\(suffix)", counter: counter, time: now,
                    maximumGap: maximumGap)
                put(
                    "storage.io.\(identity).\(suffix)", label + " · " + name, .storage, unit, rate,
                    source: "IOBlockStorageDriver Statistics", derived: true,
                    meaning:
                        "Block-driver counter delta / monotonic seconds. \(virtual ? "Virtual media; excluded from physical-drive overview.":"Physical interconnect: "+medium).",
                    raw: key, status: rate == nil ? .collecting : .live, freshness: maximumGap)
                if unit == .bytesPerSecond {
                    put(
                        "storage.io.\(identity).\(suffix)Total",
                        label + " · cumulative " + name.lowercased(), .storage, .bytes, counter,
                        source: "IOBlockStorageDriver Statistics",
                        meaning:
                            "Cumulative kernel-driver bytes since driver reset, not drive-lifetime SMART totals.",
                        raw: key, freshness: maximumGap)
                }
                if !virtual, let rate {
                    if suffix == "read" {
                        readSum += rate
                        readValid += 1
                    }
                    if suffix == "write" {
                        writeSum += rate
                        writeValid += 1
                    }
                }
            }
        }
        put(
            "storage.read", "Physical-drive read", .storage, .bytesPerSecond,
            readValid > 0 ? readSum : nil, source: "IOBlockStorageDriver", derived: true,
            meaning:
                "Sum of available block-driver read rates excluding known virtual/image interconnects. APFS logical volumes are not added. Read and write coverage are independent.",
            status: readValid > 0 ? .live : .collecting, freshness: maximumGap)
        put(
            "storage.write", "Physical-drive write", .storage, .bytesPerSecond,
            writeValid > 0 ? writeSum : nil, source: "IOBlockStorageDriver", derived: true,
            meaning:
                "Sum of available block-driver write rates excluding known virtual/image interconnects. APFS logical volumes are not added. Missing/reset write counters never become zero because a read counter is valid.",
            status: writeValid > 0 ? .live : .collecting, freshness: maximumGap)
    }
    private func collectSMART() {
        let rows = bridgeRows(PulseNVMeRead())
        for row in rows {
            let id = row["id"] as? String ?? "drive"
            let ok = number(row["status"]) == 0
            put(
                "storage.smart", "SMART / NVMe health", .storage, .count,
                text: ok ? "NVMe health readable" : nil, source: "NVMe SMARTReadData",
                status: ok ? .live : .unavailable, freshness: 150,
                limitation: ok
                    ? "Hardware-reported lifetime data. Wear may exceed 100%; no lifetime estimates are inferred."
                    : "NVMe interface exists but the read-only plug-in call failed.")
            for (key, name, unit) in [
                ("temperature", "Drive temperature", MetricUnit.celsius),
                ("critical", "Critical warning bitfield", .count),
                ("wear", "Lifetime endurance used", .percent),
                ("spare", "Available spare", .percent),
                ("written", "Lifetime data written", .bytes),
                ("read", "Lifetime data read", .bytes), ("hours", "Power-on hours", .count),
                ("errors", "Media/data-integrity errors", .count),
            ] {
                if let value = number(row[key]) {
                    put(
                        "storage.nvme.\(id).\(key)", name, .storage, unit, value,
                        source: "NVMe SMARTReadData",
                        derived: key == "written" || key == "read" || key == "temperature",
                        meaning: key == "written" || key == "read"
                            ? "Hardware lifetime data units × 512,000 bytes per NVMe specification; distinct from session/kernel-driver totals."
                            : "Hardware-reported NVMe SMART log. Temperature = little-endian Kelvin − 273.15; counters are decoded as full 128-bit little endian into display precision.",
                        raw: key, freshness: 150)
                }
            }
        }
    }
    private func collectTopology() {
        guard let result = StorageTopology.read() else {
            put(
                "storage.apfs", "APFS containers", .storage, .count, source: "diskutil APFS plist",
                status: .unavailable,
                limitation:
                    "The fixed read-only discovery operation failed or exceeded its three-second timeout."
            )
            return
        }
        containers = result
        put(
            "storage.apfs", "APFS containers", .storage, .count, Double(result.count),
            source: "Apple diskutil APFS plist",
            meaning:
                "Physical-store and volume topology. Virtual disk images can contain APFS containers too; capacities are never summed.",
            freshness: 150)
        for c in result {
            for (id, name, value) in [
                ("capacity", "shared capacity", c.capacity), ("free", "shared free space", c.free),
                ("used", "container allocated space", c.capacity - c.free),
            ] {
                put(
                    "storage.apfs.\(c.id).\(id)", c.device + " · " + name, .storage, .bytes, value,
                    source: "Apple diskutil APFS plist", derived: id == "used",
                    meaning:
                        "APFS container \(c.device), physical stores \(c.physicalStores.joined(separator:", ")). Each container's shared pool is represented once. Volume capacity-in-use is shown separately; metadata/snapshots can prevent volume-use sums from equalling container use.",
                    raw: c.device, freshness: 150)
            }
        }
    }
    private func collectWiFi() {
        guard let wifi = CWWiFiClient.shared().interface(), wifi.powerOn() else {
            put(
                "wifi.state", "Wi-Fi state", .network, .count, text: "Off or unavailable",
                source: "CoreWLAN", freshness: 40)
            return
        }
        put(
            "wifi.state", "Wi-Fi state", .network, .count,
            text: wifi.transmitRate() > 0 ? "Connected" : "Not associated", source: "CoreWLAN",
            freshness: 40)
        if wifi.transmitRate() > 0 {
            put(
                "wifi.signal", "Wi-Fi signal", .network, .dbm, Double(wifi.rssiValue()),
                source: "CoreWLAN", freshness: 40)
            put(
                "wifi.noise", "Wi-Fi noise", .network, .dbm, Double(wifi.noiseMeasurement()),
                source: "CoreWLAN", freshness: 40)
            put(
                "wifi.link", "Wi-Fi transmit link rate", .network, .mbps, wifi.transmitRate(),
                source: "CoreWLAN",
                meaning: "Negotiated/estimated link transmission rate, not application throughput.",
                freshness: 40)
        }
    }
    private func collectDevices() {
        let entries = services("IOHIDDevice")
        defer { entries.forEach { IOObjectRelease($0.0) } }
        for (entry, props) in entries {
            if let percentage = number(props["BatteryPercent"]), percentage >= 0, percentage <= 100
            {
                var registry: UInt64 = 0
                IORegistryEntryGetRegistryEntryID(entry, &registry)
                let name = props["Product"] as? String ?? "Connected device"
                put(
                    "devices.battery.\(registry)", name + " battery", .power, .percent, percentage,
                    source: "IORegistry HID", raw: "BatteryPercent", freshness: 40)
            }
        }
    }
    private func collectProcesses(now: Double, maximumGap: Double) {
        processRows = bridgeRows(PulseProcesses()).compactMap { row in
            guard let pid = number(row["pid"]), let name = row["name"] as? String,
                let ns = number(row["cpuNS"]), let memory = number(row["memory"]),
                let start = number(row["start"])
            else { return nil }
            let rate = rates.rate(
                id: "process.\(pid).\(start)", counter: ns, time: now, maximumGap: maximumGap)
            return ProcessReading(
                pid: Int32(pid), name: name, start: start, cpu: rate.map { $0 / 1e9 * 100 },
                memory: memory, footprint: row["footprint"] as? Bool ?? false,
                threads: Int(number(row["threads"]) ?? 0))
        }
        processesSampledAt = processRows.isEmpty ? nil : Date()
        let live = Set(processRows.map { "process.\(Double($0.pid)).\($0.start)" })
        rates.previous = rates.previous.filter {
            !$0.key.hasPrefix("process.") || live.contains($0.key)
        }
    }
}
