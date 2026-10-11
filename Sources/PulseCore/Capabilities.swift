import Foundation

public struct VerifiedCapability: Codable, Sendable {
    public var metric: Metric
    public var verified: Bool
    public var validSamples: Int
    public var lastVerified: Date?
    public var lastObserved: Date?
}

private struct CapabilityCache: Codable {
    let version: Int
    let fingerprint: String
    let smcKeys: [String: String]
    let records: [String: VerifiedCapability]
}

/// Owned by the collector actor. Discovery is a startup/login service, not a
/// second daemon, polling timer, or privileged process. Cached values are never live.
public struct CapabilityDiscovery: Sendable {
    public private(set) var records: [String: VerifiedCapability] = [:]
    public private(set) var smcKeys: [String: String] = [:]
    public private(set) var cacheMatched = false
    private var freshCounts: [String: Int] = [:]
    private var observations: [String: Date] = [:]
    private let fingerprint: String
    private let url: URL?
    private var dirty = false
    private var lastSave = Date.distantPast
    public init(fingerprint: String, directory: URL? = nil, persistent: Bool = true) {
        self.fingerprint = fingerprint
        let dir =
            directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!.appendingPathComponent("Pulse")
        url = persistent ? dir.appendingPathComponent("capabilities-v1.json") : nil
        if let url, let data = try? Data(contentsOf: url), data.count < 4_000_000,
            let cache = try? JSONDecoder().decode(CapabilityCache.self, from: data),
            cache.version == 1, cache.fingerprint == fingerprint
        {
            records = cache.records
            smcKeys = cache.smcKeys
            cacheMatched = true
        }
    }
    public mutating func setSMCKeys(_ keys: [String: String]) {
        smcKeys = keys
        dirty = true
    }
    public mutating func invalidateFreshness() {
        freshCounts.removeAll()
        observations.removeAll()
    }
    public static func valid(_ metric: Metric, at date: Date) -> Bool {
        guard metric.effectiveStatus(at: date) == .live, let time = metric.sampledAt,
            time <= date.addingTimeInterval(1), !metric.source.isEmpty, !metric.meaning.isEmpty
        else { return false }
        if let text = metric.text { return !text.isEmpty && text != "Unknown" }
        guard let value = metric.value, value.isFinite else { return false }
        switch metric.unit {
        case .percent: return value >= 0 && (value <= 100 || metric.id.contains(".wear"))
        case .celsius: return value >= 10 && value < 150
        case .rpm: return value >= 0 && value < 30_000
        case .mhz: return value > 0 && value < 20_000
        case .watts:
            return metric.id == "battery.power" ? abs(value) < 1000 : value >= 0 && value < 5000
        case .dbm: return value >= -150 && value <= 0
        case .milliamps: return abs(value) < 1_000_000
        default: return value >= 0
        }
    }
    public mutating func observe(_ metrics: [Metric], at date: Date) -> [Metric] {
        let result = metrics.map { original in
            var metric = original
            var record =
                records[metric.id]
                ?? VerifiedCapability(
                    metric: metric, verified: false, validSamples: 0, lastVerified: nil,
                    lastObserved: nil)
            if Self.valid(metric, at: date), let stamp = metric.sampledAt {
                if observations[metric.id] != stamp {
                    let separated =
                        observations[metric.id].map { stamp.timeIntervalSince($0) > 0.05 } ?? true
                    if separated {
                        freshCounts[metric.id, default: 0] += 1
                        observations[metric.id] = stamp
                    }
                }
                let count = freshCounts[metric.id] ?? 0
                if count >= 2 {
                    if !record.verified { dirty = true }
                    record.verified = true
                    record.lastVerified = stamp
                } else {
                    metric.value = nil
                    metric.text = nil
                    metric.status = .collecting
                }
                record.validSamples = count
                record.lastObserved = stamp
            } else {
                // A valid old reading is not presented after its freshness deadline.
                if metric.status == .live {
                    metric.status = .stale
                    metric.value = nil
                    metric.text = nil
                }
                if original.value != nil && original.status == .live
                    && original.effectiveStatus(at: date) == .live
                {
                    metric.status = .unavailable
                    metric.value = nil
                    metric.text = nil
                }
            }
            record.metric = metric
            records[metric.id] = record
            return metric
        }
        if records.count > 2048 {
            let newest = records.sorted {
                ($0.value.lastObserved ?? .distantPast) > ($1.value.lastObserved ?? .distantPast)
            }.prefix(2048)
            records = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
            let retained = Set(records.keys)
            freshCounts = freshCounts.filter { retained.contains($0.key) }
            observations = observations.filter { retained.contains($0.key) }
            dirty = true
        }
        return result
    }
    public var supportedIDs: Set<String> { Set(records.filter { $0.value.verified }.keys) }
    public mutating func save(force: Bool = false, now: Date = Date()) {
        guard let url, force || dirty || now.timeIntervalSince(lastSave) >= 300 else { return }
        // A count/time refresh is batched; filesystem errors never stop monitoring.
        if !force && now.timeIntervalSince(lastSave) < 10 { return }
        let cache = CapabilityCache(
            version: 1, fingerprint: fingerprint, smcKeys: smcKeys, records: records)
        if let data = try? JSONEncoder().encode(cache) {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? data.write(to: url, options: .atomic)) != nil {
                dirty = false
                lastSave = now
            }
        }
    }
}
