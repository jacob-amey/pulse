import SwiftUI
import AppKit
import ServiceManagement
import PulseCore
import OSLog
import Observation
import UniformTypeIdentifiers
import Accessibility

@MainActor @Observable final class PulseStore {
    @ObservationIgnored var snapshot = Snapshot()
    var metrics: [Metric] = []
    var processes: [ProcessReading] = []
    var volumes: [VolumeReading] = []
    var interfaces: [InterfaceReading] = []
    var containers: [APFSContainerReading] = []
    var sampleDate = Date()
    var supportedIDs = Set<String>()
    var dashboardVisible = true
    var insights: [String: ProcessInsight] = [:]
    var configuration: DashboardConfiguration {
        didSet {
            if let data = try? JSONEncoder().encode(configuration) {
                UserDefaults.standard.set(data, forKey: "dashboard-v1")
            }
        }
    }
    @ObservationIgnored private var trendGaps = Set<String>()
    @ObservationIgnored private var metricIndex: [String: Metric] = [:]
    @ObservationIgnored private var insightTracker = ProcessInsightTracker()
    @ObservationIgnored private var historyWriter: Task<Void, Never>?
    @ObservationIgnored private var lastProcessSample: Date?
    @ObservationIgnored private let menuRenderer = MenuSummaryRenderer()
    var trends: [String: [TrendSample]] = [:]
    var paused = false {
        didSet {
            guard oldValue != paused else { return }
            AccessibilityNotification.Announcement(
                paused
                    ? "Monitoring paused. Historical readings remain available."
                    : "Monitoring resumed."
            ).post()
            if oldValue && !paused { Task { await collector.resetAfterWake() } }
        }
    }
    var selection = "Overview" { didSet { UserDefaults.standard.set(selection, forKey: "page") } }
    var window = HistoryWindow.five
    var favorites: Set<String> {
        didSet { UserDefaults.standard.set(Array(favorites), forKey: "favorites") }
    }
    var pinned: Set<String> {
        didSet { UserDefaults.standard.set(Array(pinned), forKey: "pinned") }
    }
    var temperatureF: Bool {
        didSet { UserDefaults.standard.set(temperatureF, forKey: "fahrenheit") }
    }
    var transferBits: Bool { didSet { UserDefaults.standard.set(transferBits, forKey: "bits") } }
    var interval: Double { didSet { UserDefaults.standard.set(interval, forKey: "interval") } }
    var economy: Bool { didSet { UserDefaults.standard.set(economy, forKey: "economy") } }
    var appearance: String {
        didSet {
            UserDefaults.standard.set(appearance, forKey: "appearance")
            applyAppearance()
        }
    }
    var message: String? {
        didSet {
            if let message, oldValue != message {
                AccessibilityNotification.Announcement(message).post()
            }
        }
    }
    var historyIssue: String? {
        didSet {
            if let historyIssue, oldValue != historyIssue {
                AccessibilityNotification.Announcement(historyIssue).post()
            }
        }
    }
    var loginEnabled = SMAppService.mainApp.status == .enabled
    let collector = TelemetryCollector()
    let history = HistoryStore()
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var verificationURL: URL?
    @ObservationIgnored private var verificationCount = 0
    private let logger = Logger(subsystem: "com.pulse.monitor", category: "lifecycle")
    var units: DisplayUnits { DisplayUnits(fahrenheit: temperatureF, bits: transferBits) }
    init() {
        let defaults = UserDefaults.standard
        var savedConfiguration =
            defaults.data(forKey: "dashboard-v1").flatMap {
                try? JSONDecoder().decode(DashboardConfiguration.self, from: $0)
            } ?? DashboardConfiguration()
        savedConfiguration.normalize()
        configuration = savedConfiguration
        favorites = Set(defaults.stringArray(forKey: "favorites") ?? [])
        pinned = Set(defaults.stringArray(forKey: "pinned") ?? [])
        temperatureF = defaults.bool(forKey: "fahrenheit")
        transferBits = defaults.bool(forKey: "bits")
        let savedInterval = defaults.double(forKey: "interval")
        interval = [0.5, 1, 2, 5, 10].contains(savedInterval) ? savedInterval : 0.5
        economy =
            defaults.object(forKey: "economy") == nil ? true : defaults.bool(forKey: "economy")
        appearance = defaults.string(forKey: "appearance") ?? "System"
        if !defaults.bool(forKey: "schedule-v2") && savedInterval == 1 {
            interval = 0.5
            defaults.set(0.5, forKey: "interval")
        }
        defaults.set(true, forKey: "schedule-v2")
        configuration.order += pinned.filter { !configuration.order.contains($0) }.sorted()
        if let page = defaults.string(forKey: "page"), PulsePage.names.contains(page) {
            selection = page
        }
        if let index = CommandLine.arguments.firstIndex(of: "--verification-record"),
            CommandLine.arguments.count > index + 1
        {
            verificationURL = URL(fileURLWithPath: CommandLine.arguments[index + 1])
            FileManager.default.createFile(atPath: verificationURL!.path, contents: nil)
        }
        applyAppearance()
        let center = NSWorkspace.shared.notificationCenter
        observers.append(
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main)
            { [weak self] _ in
                Task {
                    await self?.collector.resetAfterWake()
                    self?.logger.info("Collectors reset after wake")
                }
            })
        observers.append(
            center.addObserver(
                forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
            ) { [weak self] _ in Task { await self?.history.checkpoint() } })
        observers.append(
            center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main)
            { [weak self] _ in Task { await self?.collector.mountedDevicesChanged() } })
        observers.append(
            center.addObserver(
                forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main
            ) { [weak self] _ in Task { await self?.collector.mountedDevicesChanged() } })
        monitor = Task { [weak self] in
            guard let self else { return }
            logger.info("Pulse 1.0.0 build 4 monitoring started")
            var deadline = SampleDeadline(), previousInterval = 0.0
            while !Task.isCancelled {
                let visible =
                    verificationCount == 0
                    || NSApp.windows.contains {
                        $0.isVisible && !$0.isMiniaturized && $0.identifier?.rawValue == "dashboard"
                    }
                if dashboardVisible != visible { dashboardVisible = visible }
                let actual = economy && !visible ? max(5, interval) : interval
                if actual != previousInterval {
                    deadline.reset()
                    previousInterval = actual
                }
                if !paused {
                    let needsProcesses =
                        visible && ["CPU", "Memory", "Processes"].contains(selection)
                    let next = await collector.sample(
                        includeProcesses: needsProcesses, interval: actual)
                    if Task.isCancelled { break }
                    snapshot = next
                    sampleDate = next.date
                    metrics = next.metrics
                    supportedIDs = next.supportedIDs
                    metricIndex = Dictionary(uniqueKeysWithValues: next.metrics.map { ($0.id, $0) })
                    volumes = next.volumes
                    interfaces = next.interfaces
                    containers = next.containers
                    if next.processesSampledAt != lastProcessSample || !needsProcesses {
                        processes = next.processes
                        lastProcessSample = next.processesSampledAt
                        insights = insightTracker.update(
                            processes, physicalRAM: next.metric("memory.total")?.value ?? 0,
                            time: ProcessInfo.processInfo.systemUptime)
                    }
                    let visibleIDs =
                        visible && selection == "Overview"
                        ? Set(
                            configuration.order.filter { !self.configuration.hidden.contains($0) })
                        : Set<String>()
                    trendGaps.formIntersection(visibleIDs)
                    for id in trends.keys where !visibleIDs.contains(id) {
                        trends.removeValue(forKey: id)
                    }
                    for metric in next.metrics
                    where visibleIDs.contains(metric.id)
                        && metric.effectiveStatus(at: next.date) != .live
                    { trendGaps.insert(metric.id) }
                    for metric in next.metrics
                    where visibleIDs.contains(metric.id)
                        && metric.effectiveStatus(at: next.date) == .live
                    {
                        if let value = metric.value, let date = metric.sampledAt,
                            trends[metric.id]?.last?.date != date
                        {
                            var points = trends[metric.id] ?? []
                            let hasGap =
                                trendGaps.remove(metric.id) != nil
                                || points.last.map {
                                    date.timeIntervalSince($0.date) > max(3, metric.freshness)
                                } == true
                            let segment = (points.last?.segment ?? 0) + (hasGap ? 1 : 0)
                            points.append(TrendSample(date: date, value: value, segment: segment))
                            points.removeAll { $0.date < date.addingTimeInterval(-120) }
                            if points.count > 240 { points.removeFirst(points.count - 240) }
                            trends[metric.id] = points
                        }
                    }
                    // Serialization and maintenance belong to the history actor. One
                    // pending write applies backpressure rather than unbounded tasks.
                    await historyWriter?.value
                    historyWriter = Task {
                        await self.history.record(next, expectedInterval: actual)
                    }
                    if verificationCount % 20 == 0 { historyIssue = await history.issue }
                    verificationCount += 1
                    if verificationCount % 10 == 0, let verificationURL {
                        let encoder = JSONEncoder()
                        encoder.dateEncodingStrategy = .iso8601
                        if let data = try? encoder.encode(next),
                            let file = try? FileHandle(forWritingTo: verificationURL)
                        {
                            do {
                                try file.seekToEnd()
                                try file.write(contentsOf: data)
                                try file.write(contentsOf: Data([10]))
                                try file.close()
                            } catch { logger.error("Verification export write failed") }
                        }
                    }
                }
                let delay = deadline.delay(
                    now: ProcessInfo.processInfo.systemUptime, interval: actual)
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }
    var hasReadings: Bool { metrics.contains { $0.status == .live } }
    var availableMetrics: [Metric] {
        metrics.filter {
            supportedIDs.contains($0.id) && $0.status != .unsupported && $0.status != .blocked
        }
    }
    var menuImage: NSImage {
        menuRenderer.image(
            metrics: configuration.menuItems.map { id in
                metric(id)
                    ?? Metric(
                        id, "Saved reading", .hardware, configuration.menuUnits[id] ?? .percent,
                        source: "Saved preference", status: .collecting)
            }, units: units, paused: paused)
    }
    func toggleMenuPin(_ id: String) {
        if configuration.menuItems.contains(id) {
            configuration.menuItems.removeAll { $0 == id }
        } else if supportedIDs.contains(id), configuration.menuItems.count < 6 {
            configuration.menuUnits[id] = metric(id)?.unit
            configuration.menuItems.append(id)
        }
    }
    func hideBlock(_ id: String) { configuration.hidden.insert(id) }
    func restoreLayout() {
        configuration.order = DashboardConfiguration.defaults
        configuration.hidden = []
        pinned = []
    }

    func applyAppearance() {
        NSApp?.appearance =
            appearance == "Dark"
            ? NSAppearance(named: .darkAqua)
            : appearance == "Light" ? NSAppearance(named: .aqua) : nil
    }
    func toggleFavorite(_ id: String) {
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
    }
    func isOverviewVisible(_ id: String) -> Bool {
        configuration.order.contains(id) && !configuration.hidden.contains(id)
    }
    func togglePin(_ id: String) {
        if isOverviewVisible(id) {
            configuration.hidden.insert(id)
        } else {
            if !configuration.order.contains(id) { configuration.order.append(id) }
            configuration.hidden.remove(id)
            if !DashboardConfiguration.defaults.contains(id) { pinned.insert(id) }
        }
    }
    func metric(_ id: String) -> Metric? {
        _ = metrics
        return metricIndex[id]
    }
    func formatted(_ id: String) -> String { units.format(metric: metric(id)) }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginEnabled = SMAppService.mainApp.status == .enabled
            if SMAppService.mainApp.status == .requiresApproval {
                message =
                    "Allow Pulse in System Settings → General → Login Items to finish enabling launch at login."
            }
        } catch {
            loginEnabled = SMAppService.mainApp.status == .enabled
            message =
                "Launch at login could not be changed: \(error.localizedDescription). Install Pulse in Applications and try again."
        }
    }
    func saveExport(metrics: [Metric], json: Bool, diagnostic: Bool = false) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [json ? .json : .commaSeparatedText]
        panel.nameFieldStringValue =
            diagnostic ? "Pulse-Diagnostics.json" : "Pulse-History." + (json ? "json" : "csv")
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            Task {
                do {
                    let data: Data
                    if diagnostic {
                        let encoder = JSONEncoder()
                        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                        encoder.dateEncodingStrategy = .iso8601
                        struct Diagnostics: Codable {
                            let appVersion: String, build: Int, date: Date, model: String,
                                os: String, capabilities: [Metric], collectionMilliseconds: Double,
                                historyIssue: String?
                        }
                        data = try encoder.encode(
                            Diagnostics(
                                appVersion: "1.0.0", build: 4, date: Date(),
                                model: sysctlString("hw.model"),
                                os: ProcessInfo.processInfo.operatingSystemVersionString,
                                capabilities: self.snapshot.metrics,
                                collectionMilliseconds: self.snapshot.collectionMilliseconds,
                                historyIssue: self.historyIssue))
                    } else {
                        data = try await self.history.export(
                            metrics: metrics, window: self.window, json: json)
                    }
                    try data.write(to: url, options: .atomic)
                    self.message = "Saved \(url.lastPathComponent)."
                } catch {
                    self.message = "Export could not be saved: \(error.localizedDescription)"
                }
            }
        }
    }
    func shutdown() async {
        monitor?.cancel()
        await monitor?.value
        await historyWriter?.value
        await history.checkpoint()
        await collector.close()
        logger.info("Monitoring stopped; history checkpointed")
    }
    func quit() { NSApp.terminate(nil) }
}
struct TrendSample {
    let date: Date, value: Double
    let segment: Int
}
enum PulsePage {
    static let names = [
        "Overview", "CPU", "GPU", "Memory", "Storage", "Network", "Thermals & Fans",
        "Power & Battery", "Processes", "All Sensors",
    ]
    static func symbol(_ page: String) -> String {
        switch page {
        case "Overview": return "square.grid.2x2"
        case "Processes": return "list.bullet.rectangle"
        case "All Sensors": return "waveform.path.ecg"
        default: return PulseCore.Category(rawValue: page)?.symbol ?? "circle"
        }
    }
}
