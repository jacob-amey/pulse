import XCTest
@testable import PulseCore

final class ImprovementTests: XCTestCase {
    func testHistoryMeanStaysWithinMeasuredEnvelopeAcrossBinAndFlushBoundaries() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let history = HistoryStore(directory: dir),
            base = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970 / 5) * 5)
        func snapshot(_ offset: Double, _ value: Double) -> Snapshot {
            var s = Snapshot()
            s.date = base.addingTimeInterval(offset)
            s.metrics = [metric(value, time: s.date.timeIntervalSince1970)]
            return s
        }
        await history.record(snapshot(4, 90))
        await history.checkpoint()
        await history.record(snapshot(5.5, 10))
        let points = await history.points(
            id: "gpu.utilization", window: .minute, now: base.addingTimeInterval(6))
        let last = try XCTUnwrap(points.last)
        XCTAssertEqual(last.value, 50, accuracy: 0.0001)
        XCTAssertEqual(last.minimum, 10)
        XCTAssertEqual(last.maximum, 90)
        XCTAssertGreaterThanOrEqual(last.value, last.minimum)
        XCTAssertLessThanOrEqual(last.value, last.maximum)
        await history.checkpoint()
        let persisted = await HistoryStore(directory: dir).points(
            id: "gpu.utilization", window: .minute, now: base.addingTimeInterval(6))
        XCTAssertEqual(persisted.last?.maximum, 90)
    }
    func testProcessShareRequiresPhysicalFootprintAndVerifiedDenominator() {
        let process = ProcessReading(
            pid: 1, name: "fixture", start: 1, cpu: 0, memory: 50, footprint: true, threads: 1)
        XCTAssertEqual(process.installedMemoryShare(100), 50)
        for ram in [Double?.none, 0, -1, .nan, .infinity] {
            XCTAssertNil(process.installedMemoryShare(ram))
        }
        let resident = ProcessReading(
            pid: 1, name: "fixture", start: 1, cpu: 0, memory: 50, footprint: false, threads: 1)
        XCTAssertNil(resident.installedMemoryShare(100))
    }
    func testCurrentFormattingExcludesUnavailableAndStaleButPreservesZero() {
        let units = DisplayUnits(), now = Date(timeIntervalSince1970: 100)
        var reading = metric(0, time: 100)
        XCTAssertEqual(units.format(metric: reading, at: now), "0.0 %")
        for status in [
            CollectionStatus.collecting, .unavailable, .permission, .unsupported, .blocked, .stale,
        ] {
            reading.status = status
            XCTAssertEqual(units.format(metric: reading, at: now), "—")
        }
        reading.status = .live
        reading.value = 42
        XCTAssertEqual(units.format(metric: reading, at: now.addingTimeInterval(6)), "—")
        XCTAssertEqual(units.format(metric: nil, at: now), "—")
    }
    func testFormattingHandlesIntegerBoundariesAndConvertedOverflow() {
        let units = DisplayUnits()
        for value in [
            Double(Int64.max), Double(Int64.min), Double.greatestFiniteMagnitude,
            -Double.greatestFiniteMagnitude,
        ] {
            XCTAssertFalse(units.format(value, unit: .bytes).isEmpty)
        }
        XCTAssertEqual(
            DisplayUnits(bits: true).format(Double.greatestFiniteMagnitude, unit: .bytesPerSecond),
            "—")
        XCTAssertEqual(
            DisplayUnits(fahrenheit: true).format(Double.greatestFiniteMagnitude, unit: .celsius),
            "—")
        XCTAssertEqual(units.format(.nan, unit: .bytes), "—")
    }
    func testRearrangingSkipsUnsupportedSlotsAndKeepsSavedItems() {
        var config = DashboardConfiguration()
        let supported: Set<String> = ["cpu.utilization", "memory.percent"]
        config.move("memory.percent", by: -1, among: supported)
        XCTAssertEqual(
            config.order.filter { supported.contains($0) }, ["memory.percent", "cpu.utilization"])
        XCTAssertTrue(config.order.contains("gpu.utilization"))
        config.move("memory.percent", by: -1, among: supported)
        XCTAssertEqual(
            config.order.filter { supported.contains($0) }, ["memory.percent", "cpu.utilization"])
        config.move("cpu.utilization", by: 1, among: [])
        XCTAssertEqual(
            config.order.filter { supported.contains($0) }, ["memory.percent", "cpu.utilization"])
    }
    func testConfigurationRecoveryOrderingAndPersistence() throws {
        var config = DashboardConfiguration()
        config.order = ["memory.percent", "memory.percent", "cpu.utilization", "extra.sensor"]
        config.hidden = ["memory.percent", "absent"]
        config.menuItems = ["a", "a", "b", "c", "d", "e", "f", "g"]
        config.normalize()
        XCTAssertEqual(config.order.first, "memory.percent")
        XCTAssertEqual(config.order.filter { $0 == "memory.percent" }.count, 1)
        XCTAssertFalse(config.hidden.contains("absent"))
        XCTAssertEqual(config.menuItems.count, 6)
        config.move("cpu.utilization", by: -1)
        XCTAssertEqual(config.order.first, "cpu.utilization")
        let data = try JSONEncoder().encode(config)
        XCTAssertEqual(try JSONDecoder().decode(DashboardConfiguration.self, from: data), config)
    }
    func testDeadlineDoesNotAccumulateCollectionTimeOrCatchUpBursts() {
        var clock = SampleDeadline()
        XCTAssertEqual(clock.delay(now: 0, interval: 0.5), 0.5)
        XCTAssertEqual(clock.delay(now: 0.65, interval: 0.5), 0.35, accuracy: 0.00001)
        XCTAssertEqual(clock.delay(now: 4, interval: 0.5), 0.5)
        clock.reset()
        XCTAssertEqual(clock.delay(now: 5, interval: 5), 5)
    }
    private func metric(_ value: Double?, time: Double, status: CollectionStatus = .live) -> Metric
    {
        Metric(
            "gpu.utilization", "GPU", .gpu, .percent, source: "fixture", value: value,
            meaning: "Reported activity percentage", status: status,
            sampledAt: Date(timeIntervalSince1970: time), freshness: 5)
    }
    func testDiscoveryRequiresDistinctValidSamplesAndPreservesZero() {
        var discovery = CapabilityDiscovery(fingerprint: "fixture", persistent: false)
        let first = metric(0, time: 100)
        XCTAssertEqual(
            discovery.observe([first], at: Date(timeIntervalSince1970: 100))[0].status, .collecting)
        _ = discovery.observe([first], at: Date(timeIntervalSince1970: 101))
        XCTAssertFalse(discovery.supportedIDs.contains(first.id))
        let next = discovery.observe([metric(0, time: 102)], at: Date(timeIntervalSince1970: 102))[
            0]
        XCTAssertEqual(next.status, .live)
        XCTAssertEqual(next.value, 0)
        XCTAssertTrue(discovery.supportedIDs.contains(first.id))
        let stale = discovery.observe(
            [metric(50, time: 102)], at: Date(timeIntervalSince1970: 110))[0]
        XCTAssertEqual(stale.status, .stale)
        XCTAssertNil(stale.value)
        let bad = discovery.observe([metric(101, time: 111)], at: Date(timeIntervalSince1970: 111))[
            0]
        XCTAssertEqual(bad.status, .unavailable)
        XCTAssertNil(bad.value)
        discovery.invalidateFreshness()
        XCTAssertEqual(
            discovery.observe([metric(30, time: 112)], at: Date(timeIntervalSince1970: 112))[0]
                .status, .collecting)
    }
    func testDiscoveryCacheIsBoundToHardwareAndBuildAndDoesNotMakeValuesLive() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        var registry = CapabilityDiscovery(fingerprint: "Mac-A|OS-A", directory: dir)
        _ = registry.observe([metric(20, time: 100)], at: Date(timeIntervalSince1970: 100))
        _ = registry.observe([metric(21, time: 101)], at: Date(timeIntervalSince1970: 101))
        registry.save(force: true)
        var cached = CapabilityDiscovery(fingerprint: "Mac-A|OS-A", directory: dir)
        XCTAssertTrue(cached.cacheMatched)
        XCTAssertTrue(cached.supportedIDs.contains("gpu.utilization"))
        XCTAssertEqual(
            cached.observe([metric(25, time: 200)], at: Date(timeIntervalSince1970: 200))[0].status,
            .collecting)
        XCTAssertFalse(CapabilityDiscovery(fingerprint: "Mac-A|OS-B", directory: dir).cacheMatched)
    }
    func testInsightsSustainHysteresisSystemProtectionAndIdentity() {
        var tracker = ProcessInsightTracker()
        func process(_ memory: Double, name: String = "Safari", start: Double = 1) -> ProcessReading
        {
            ProcessReading(
                pid: 42, name: name, start: start, cpu: 10, memory: memory, footprint: true,
                threads: 2)
        }
        for t in stride(from: 0.0, through: 28, by: 2) {
            XCTAssertTrue(tracker.update([process(50)], physicalRAM: 100, time: t).isEmpty)
        }
        let active = tracker.update([process(50)], physicalRAM: 100, time: 30)
        XCTAssertTrue(active.values.first!.recommendsReview)
        XCTAssertTrue(active.values.first!.explanation.contains("50% of installed RAM"))
        XCTAssertFalse(tracker.update([process(10)], physicalRAM: 100, time: 32).isEmpty)
        for t in stride(from: 34.0, through: 48, by: 2) {
            _ = tracker.update([process(10)], physicalRAM: 100, time: t)
        }
        XCTAssertTrue(tracker.update([process(10)], physicalRAM: 100, time: 50).isEmpty)
        var system = ProcessInsightTracker()
        for t in stride(from: 0.0, through: 30, by: 2) {
            _ = system.update([process(50, name: "kernel_task")], physicalRAM: 100, time: t)
        }
        XCTAssertFalse(
            system.update([process(50, name: "kernel_task")], physicalRAM: 100, time: 32).values
                .first!.recommendsReview)
        XCTAssertTrue(
            system.update([process(50, name: "kernel_task", start: 2)], physicalRAM: 100, time: 34)
                .isEmpty)
    }
    func testCapabilityCacheIsBoundedAcrossDeviceChurn() {
        var registry = CapabilityDiscovery(fingerprint: "fixture", persistent: false)
        let samples = (0..<2100).map { i -> Metric in
            var m = metric(20, time: Double(i + 100))
            m = Metric(
                "device.\(i)", "Device", .gpu, .percent, source: "fixture", value: 20,
                meaning: "Reported percentage", status: .live, sampledAt: m.sampledAt)
            return m
        }
        _ = registry.observe(samples, at: Date(timeIntervalSince1970: 2200))
        XCTAssertLessThanOrEqual(registry.records.count, 2048)
    }
    func testOneMissingSensorDoesNotCreateGapsInOtherSensors() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HistoryStore(directory: dir), base = Date()
        for i in 0..<4 {
            var s = Snapshot()
            s.date = base.addingTimeInterval(Double(i))
            var healthy = metric(20, time: s.date.timeIntervalSince1970)
            healthy = Metric(
                "healthy", "Healthy", .memory, .bytes, source: "fixture", value: 20,
                meaning: "Bytes", status: .live, sampledAt: s.date)
            let intermittent = metric(
                i == 2 ? nil : 30, time: s.date.timeIntervalSince1970,
                status: i == 2 ? .unavailable : .live)
            s.metrics = [healthy, intermittent]
            await store.record(s)
        }
        let healthy = await store.points(
            id: "healthy", window: .minute, now: base.addingTimeInterval(4))
        let intermittent = await store.points(
            id: "gpu.utilization", window: .minute, now: base.addingTimeInterval(4))
        XCTAssertEqual(Set(healthy.map(\.segment)).count, 1)
        XCTAssertEqual(Set(intermittent.map(\.segment)).count, 2)
    }
    func testPendingHistoryVisibleWithoutFlushAndSlowProviderGap() async {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let history = HistoryStore(directory: dir), base = Date()
        func sample(_ offset: Double) -> Snapshot {
            var s = Snapshot()
            s.date = base.addingTimeInterval(offset)
            s.metrics = [metric(offset, time: s.date.timeIntervalSince1970)]
            return s
        }
        await history.record(sample(0))
        await history.record(sample(1))
        let points = await history.points(
            id: "gpu.utilization", window: .minute, now: base.addingTimeInterval(2))
        XCTAssertFalse(points.isEmpty)
        XCTAssertEqual(HistoryStatistics(points: points).maximum, 1)
        await history.record(sample(8))
        let gapped = await history.points(
            id: "gpu.utilization", window: .minute, now: base.addingTimeInterval(9))
        XCTAssertEqual(Set(gapped.map(\.segment)).count, 2)
    }
}
