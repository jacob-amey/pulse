import Foundation

public enum Category: String, Codable, CaseIterable, Identifiable, Sendable {
    case cpu = "CPU", gpu = "GPU", memory = "Memory", storage = "Storage", network = "Network",
        thermals = "Thermals & Fans", power = "Power & Battery", hardware = "Hardware"
    public var id: String { rawValue }
    public var symbol: String {
        switch self {
        case .cpu: return "cpu"
        case .gpu: return "square.stack.3d.up"
        case .memory: return "memorychip"
        case .storage: return "internaldrive"
        case .network: return "network"
        case .thermals: return "thermometer.medium"
        case .power: return "bolt"
        case .hardware: return "laptopcomputer"
        }
    }
}
public enum CollectionStatus: String, Codable, CaseIterable, Sendable {
    case live = "Live", collecting = "Collecting", unsupported = "Unsupported", permission =
        "Permission required", unavailable = "Temporarily unavailable", stale = "Stale", blocked =
        "External prerequisite"
    public var symbol: String {
        switch self {
        case .live: return "checkmark.circle.fill"
        case .collecting: return "clock"
        case .unsupported: return "minus.circle"
        case .permission: return "lock"
        case .unavailable: return "exclamationmark.circle"
        case .stale: return "clock.badge.exclamationmark"
        case .blocked: return "lock.circle"
        }
    }
}
public enum MetricUnit: String, Codable, Sendable {
    case percent = "%", bytes = "B", bytesPerSecond = "B/s", celsius = "°C", rpm = "RPM", watts =
        "W", wattHours = "Wh", mhz = "MHz", seconds = "s", count = "", operations = "ops/s", dbm =
        "dBm", mbps = "Mbps", milliamps = "mA", millivolts = "mV", milliampHours = "mAh"
}
public struct Metric: Identifiable, Codable, Sendable {
    public let id: String
    public var name: String
    public var category: Category
    public var unit: MetricUnit
    public var source: String
    public var applicability: String
    public var derived: Bool
    public var meaning: String
    public var permission: String
    public var rawID: String
    public var value: Double?
    public var text: String?
    public var status: CollectionStatus
    public var sampledAt: Date?
    public var freshness: Double
    public var limitation: String
    public init(
        _ id: String, _ name: String, _ category: Category, _ unit: MetricUnit, source: String,
        value: Double? = nil, text: String? = nil, derived: Bool = false, meaning: String = "",
        applicability: String = "This Mac", permission: String = "None", rawID: String = "",
        status: CollectionStatus = .collecting, sampledAt: Date? = nil, freshness: Double = 5,
        limitation: String = ""
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.unit = unit
        self.source = source
        self.value = value
        self.text = text
        self.derived = derived
        self.meaning = meaning
        self.applicability = applicability
        self.permission = permission
        self.rawID = rawID
        self.status = status
        self.sampledAt = sampledAt
        self.freshness = freshness
        self.limitation = limitation
    }
    public func effectiveStatus(at date: Date = Date()) -> CollectionStatus {
        if status == .live, let time = sampledAt, date.timeIntervalSince(time) > freshness {
            return .stale
        }
        return status
    }
}
public struct ProcessReading: Identifiable, Codable, Sendable {
    public let pid: Int32, name: String, start: Double, cpu: Double?, memory: Double,
        footprint: Bool, threads: Int
    public var id: String { "\(pid)-\(start)" }
    public func installedMemoryShare(_ ram: Double?) -> Double? {
        guard footprint, let ram, ram.isFinite, ram > 0, memory.isFinite, memory >= 0 else {
            return nil
        }
        let share = memory / ram * 100
        return share.isFinite ? share : nil
    }
}
public struct VolumeReading: Identifiable, Codable, Sendable {
    public let path: String, device: String, fileSystem: String, total: Double, free: Double,
        available: Double
    public var id: String { device + path }
}
public struct InterfaceReading: Identifiable, Codable, Sendable {
    public let name: String, up: Bool, addresses: [String], received: Double, sent: Double,
        download: Double?, upload: Double?
    public var id: String { name }
}
public struct Snapshot: Codable, Sendable {
    public var date: Date = Date()
    public var metrics: [Metric] = []
    public var supportedIDs: Set<String> = []
    public var samplingInterval: Double = 1
    public var processDemand: Bool = false
    public var processes: [ProcessReading] = []
    public var processesSampledAt: Date?
    public var volumes: [VolumeReading] = []
    public var interfaces: [InterfaceReading] = []
    public var containers: [APFSContainerReading] = []
    public var collectionMilliseconds: Double = 0
    public var deniedProcesses: Int = 0
    public init() {}
    public func metric(_ id: String) -> Metric? { metrics.first { $0.id == id } }
}
public struct RateTracker: Sendable {
    public var previous: [String: (Double, Double)] = [:]
    public init() {}
    public mutating func rate(id: String, counter: Double, time: Double, maximumGap: Double = 10)
        -> Double?
    {
        guard counter.isFinite, time.isFinite, counter >= 0 else {
            previous.removeValue(forKey: id)
            return nil
        }
        defer { previous[id] = (counter, time) }
        guard let (old, t) = previous[id], time > t, time - t <= maximumGap, counter >= old else {
            return nil
        }
        return (counter - old) / (time - t)
    }
    public mutating func reset() { previous.removeAll() }
}
public enum ResidencyFrequency {
    // GPUPH on the verified M2 driver reserves P9–P15 although pmgr publishes P1–P8.
    // Extra states must have no residency; an unknown active state invalidates the mapping.
    public static func weighted(
        states: [(String, Double)], frequencies: [Double], allowReservedGPUStates: Bool = false
    ) -> Double? {
        guard !frequencies.isEmpty, states.allSatisfy({ $0.1.isFinite && $0.1 >= 0 }),
            frequencies.allSatisfy({ $0.isFinite && $0 > 0 })
        else { return nil }
        if states.count != frequencies.count {
            guard allowReservedGPUStates, states.count > frequencies.count,
                states.enumerated().allSatisfy({ $0.element.0 == "P\($0.offset+1)" }),
                states.dropFirst(frequencies.count).allSatisfy({ $0.1 == 0 })
            else { return nil }
        }
        let active = states.prefix(frequencies.count), total = active.reduce(0) { $0 + $1.1 }
        guard total > 0 else { return nil }
        return zip(active, frequencies).reduce(0) { $0 + $1.0.1 * $1.1 } / total
    }
}
public struct EnergyIntegrator: Sendable {
    public var wattHours: Double = 0
    private var previous: (Double, Double)?
    public init() {}
    public mutating func add(watts: Double?, time: Double, maximumGap: Double = 10) -> Double {
        guard let w = watts, w.isFinite, w >= 0 else {
            previous = nil
            return wattHours
        }
        if let (old, t) = previous, time > t, time - t <= maximumGap {
            wattHours += (old + w) * 0.5 * (time - t) / 3600
        }
        previous = (w, time)
        return wattHours
    }
}
public struct DisplayUnits: Codable, Sendable {
    public var fahrenheit: Bool = false
    public var bits: Bool = false
    public init(fahrenheit: Bool = false, bits: Bool = false) {
        self.fahrenheit = fahrenheit
        self.bits = bits
    }
    public func value(_ v: Double, unit: MetricUnit) -> Double {
        unit == .celsius && fahrenheit
            ? v * 9 / 5 + 32 : unit == .bytesPerSecond && bits ? v * 8 : v
    }
    public func format(_ value: Double?, unit: MetricUnit, text: String? = nil) -> String {
        if let text { return text }
        guard let v = value, v.isFinite else { return "—" }
        switch unit {
        case .bytes:
            if v == 0 { return "0 B" }
            // Double(Int64.max) rounds up to 2^63. Converting that boundary
            // directly traps, so clamp before conversion, including huge counters.
            let count =
                v >= Double(Int64.max) ? Int64.max : v <= Double(Int64.min) ? Int64.min : Int64(v)
            let bound = v >= Double(Int64.max) ? "≥ " : v <= Double(Int64.min) ? "≤ " : ""
            return bound + ByteCountFormatter.string(fromByteCount: count, countStyle: .binary)
        case .bytesPerSecond:
            let n = bits ? v * 8 : v
            let divisor = bits ? 1000.0 : 1024.0
            let labels =
                bits
                ? ["bit/s", "Kbit/s", "Mbit/s", "Gbit/s"] : ["B/s", "KiB/s", "MiB/s", "GiB/s"]
            guard n.isFinite else { return "—" }
            var scaled = n, index = 0
            while abs(scaled) >= divisor && index < 3 {
                scaled /= divisor
                index += 1
            }
            return String(format: scaled >= 100 ? "%.0f %@" : "%.1f %@", scaled, labels[index])
        case .celsius:
            let temperature = fahrenheit ? v * 9 / 5 + 32 : v
            guard temperature.isFinite else { return "—" }
            return String(format: "%.1f %@", temperature, fahrenheit ? "°F" : "°C")
        case .seconds:
            if v >= 3600 { return String(format: "%.1f h", v / 3600) }
            if v >= 60 { return String(format: "%.0f min", v / 60) }
            return String(format: "%.0f s", v)
        case .rpm, .count, .millivolts, .milliamps, .milliampHours:
            return String(format: "%.0f%@", v, unit.rawValue.isEmpty ? "" : " " + unit.rawValue)
        case .mhz: return String(format: "%.0f MHz", v)
        default: return String(format: "%.1f %@", v, unit.rawValue)
        }
    }
    /// A last-known number is never formatted as a current unavailable reading.
    public func format(metric: Metric?, at date: Date = Date()) -> String {
        guard let metric, metric.effectiveStatus(at: date) == .live else { return "—" }
        return format(metric.value, unit: metric.unit, text: metric.text)
    }
}
public enum HistoryWindow: Int, CaseIterable, Identifiable, Sendable {
    case minute = 60, five = 300, fifteen = 900, hour = 3600, day = 86400
    public var id: Int { rawValue }
    public var label: String {
        switch self {
        case .minute: return "1 minute"
        case .five: return "5 minutes"
        case .fifteen: return "15 minutes"
        case .hour: return "1 hour"
        case .day: return "24 hours"
        }
    }
}
public struct HistoryPoint: Identifiable, Codable, Sendable {
    public let date: Date, value: Double, minimum: Double, maximum: Double, weight: Double,
        segment: Int
    public var id: Double { date.timeIntervalSince1970 }
}
public struct HistoryStatistics: Codable, Sendable {
    public var minimum: Double?, maximum: Double?, average: Double?, coverage: Double = 0
    public init(points: [HistoryPoint]) {
        minimum = points.map(\.minimum).min()
        maximum = points.map(\.maximum).max()
        coverage = points.reduce(0) { $0 + $1.weight }
        average = coverage > 0 ? points.reduce(0) { $0 + $1.value * $1.weight } / coverage : nil
    }
}
