import Foundation

public struct ProcessInsight: Codable, Equatable, Sendable {
    public let title: String
    public let explanation: String
    public let recommendsReview: Bool
}

/// Advisories require 30 s of consecutive samples; missing samples and PID reuse reset them.
public struct ProcessInsightTracker: Sendable {
    private var since: [String: Double] = [:]
    private var last: Double?
    private var active: [String: ProcessInsight] = [:]
    private var belowSince: [String: Double] = [:]
    public init() {}
    public mutating func update(_ processes: [ProcessReading], physicalRAM: Double, time: Double)
        -> [String: ProcessInsight]
    {
        if let last, time <= last || time - last > 12 {
            since.removeAll()
            active.removeAll()
            belowSince.removeAll()
        }
        last = time
        let live = Set(processes.map(\.id))
        since = since.filter { live.contains($0.key) }
        active = active.filter { live.contains($0.key) }
        belowSince = belowSince.filter { live.contains($0.key) }
        var result: [String: ProcessInsight] = [:]
        for process in processes {
            let share = physicalRAM > 0 && process.footprint ? process.memory / physicalRAM : 0
            let memoryHigh = share >= 0.25
            let cpuHigh = (process.cpu ?? 0) >= 150
            guard memoryHigh || cpuHigh else {
                since.removeValue(forKey: process.id)
                if let advisory = active[process.id] {
                    if share < 0.20 && (process.cpu ?? 0) < 100 {
                        let beginning = belowSince[process.id] ?? time
                        belowSince[process.id] = beginning
                        if time - beginning >= 15 {
                            active.removeValue(forKey: process.id)
                            belowSince.removeValue(forKey: process.id)
                        } else {
                            result[process.id] = advisory
                        }
                    } else {
                        belowSince.removeValue(forKey: process.id)
                        result[process.id] = advisory
                    }
                }
                continue
            }
            belowSince.removeValue(forKey: process.id)
            let beginning = since[process.id] ?? time
            since[process.id] = beginning
            guard time - beginning >= 30 || active[process.id] != nil else { continue }
            // No path or ownership information is collected: conservatively recommend
            // review only for recognizably interactive apps, never a generic daemon.
            let appNames = [
                "Safari", "Google Chrome", "Firefox", "Xcode", "Code", "Photos", "Music", "Preview",
                "Pages", "Numbers", "Keynote", "Slack", "Discord", "zoom.us", "Microsoft Word",
                "Microsoft Excel",
            ]
            let review = process.pid > 1 && appNames.contains(process.name)
            let usage =
                memoryHigh
                ? String(format: "%.0f%% of installed RAM", share * 100)
                : String(format: "%.0f%% CPU (one core = 100%%)", process.cpu ?? 0)
            result[process.id] = ProcessInsight(
                title: review ? "Review sustained usage" : "Sustained high usage",
                explanation:
                    "\(process.name) recorded sustained usage of \(usage) for at least 30 seconds. "
                    + (review
                        ? "If you no longer need this app, consider closing it after saving your work."
                        : "This may be expected work. Pulse does not recommend closing a system service."),
                recommendsReview: review)
            active[process.id] = result[process.id]
        }
        return result
    }
}
