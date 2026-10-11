import Foundation

/// Versioned preferences contain stable identifiers, never a cached numeric reading.
public struct DashboardConfiguration: Codable, Equatable, Sendable {
    public static let defaults = [
        "cpu.utilization", "gpu.utilization", "memory.percent", "storage.percent",
        "cpu.temperature", "smc.F0Ac", "battery.percent", "network.download",
    ]
    public var version = 1
    public var order: [String] = defaults
    public var hidden: Set<String> = []
    public var menuItems: [String] = ["cpu.utilization"]
    public var menuUnits: [String: MetricUnit] = ["cpu.utilization": .percent]
    public init() {}
    private enum CodingKeys: String, CodingKey { case version, order, hidden, menuItems, menuUnits }
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decodeIfPresent(Int.self, forKey: .version) ?? 1
        order = try values.decodeIfPresent([String].self, forKey: .order) ?? Self.defaults
        hidden = try values.decodeIfPresent(Set<String>.self, forKey: .hidden) ?? []
        menuItems =
            try values.decodeIfPresent([String].self, forKey: .menuItems) ?? ["cpu.utilization"]
        menuUnits =
            try values.decodeIfPresent([String: MetricUnit].self, forKey: .menuUnits) ?? [
                "cpu.utilization": .percent
            ]
    }
    public mutating func normalize() {
        var seen = Set<String>()
        order = order.filter { !$0.isEmpty && $0.count < 200 && seen.insert($0).inserted }
        order += Self.defaults.filter { !seen.contains($0) }
        hidden.formIntersection(order)
        seen.removeAll()
        menuItems = Array(menuItems.filter { seen.insert($0).inserted }.prefix(6))
        menuUnits = menuUnits.filter { menuItems.contains($0.key) }
    }
    public mutating func move(_ id: String, by offset: Int, among supported: Set<String>? = nil) {
        guard let index = order.firstIndex(of: id) else { return }
        let positions = order.indices.filter { supported?.contains(order[$0]) ?? true }
        guard let visible = positions.firstIndex(of: index) else { return }
        let target = positions[min(max(visible + offset, 0), positions.count - 1)]
        order.swapAt(index, target)
    }
}

/// A deadline skips missed ticks rather than overlapping collectors or replaying a burst.
public struct SampleDeadline: Sendable {
    private var next: Double?
    public init() {}
    public mutating func delay(now: Double, interval: Double) -> Double {
        let step = max(0.1, interval)
        var deadline = (next ?? now) + step
        if deadline <= now { deadline = now + step }
        next = deadline
        return deadline - now
    }
    public mutating func reset() { next = nil }
}
