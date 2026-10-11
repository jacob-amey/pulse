import XCTest
@testable import PulseCore
import HardwareBridge

final class PulseTests: XCTestCase {
    func testMeasuredRatesAndFirstSample() {
        var r = RateTracker()
        XCTAssertNil(r.rate(id: "a", counter: 100, time: 1))
        XCTAssertEqual(r.rate(id: "a", counter: 250, time: 2.5), 100)
    }
    func testResetsSleepGapsAndIdentity() {
        var r = RateTracker()
        _ = r.rate(id: "a", counter: 100, time: 1)
        XCTAssertNil(r.rate(id: "a", counter: 2, time: 2))
        XCTAssertEqual(r.rate(id: "a", counter: 12, time: 3), 10)
        XCTAssertNil(r.rate(id: "a", counter: 1000, time: 30))
        XCTAssertNil(r.rate(id: "b", counter: 1000, time: 31))
        XCTAssertNil(r.rate(id: "a", counter: .nan, time: 31))
    }
    func testZeroCounterIsValid() {
        var r = RateTracker()
        _ = r.rate(id: "a", counter: 0, time: 0)
        XCTAssertEqual(r.rate(id: "a", counter: 0, time: 1), 0)
    }
    func testFrequencyRejectsUnknownActiveStates() {
        let states: [(String, Double)] = [("P1", 1), ("P2", 3), ("P3", 0)]
        XCTAssertEqual(
            ResidencyFrequency.weighted(
                states: states, frequencies: [400, 800], allowReservedGPUStates: true), 700)
        XCTAssertNil(ResidencyFrequency.weighted(states: states, frequencies: [400, 800]))
        XCTAssertNil(
            ResidencyFrequency.weighted(
                states: [("P1", 1), ("P2", 3), ("P3", 1)], frequencies: [400, 800],
                allowReservedGPUStates: true))
        XCTAssertNil(
            ResidencyFrequency.weighted(states: [("P1", 0), ("P2", 0)], frequencies: [400, 800]))
        XCTAssertNil(
            ResidencyFrequency.weighted(
                states: [("Unknown", 1), ("P2", 3), ("P3", 0)], frequencies: [400, 800],
                allowReservedGPUStates: true))
    }
    func testEnergyExcludesGapsAndInvalidValues() {
        var e = EnergyIntegrator()
        _ = e.add(watts: 10, time: 0)
        XCTAssertEqual(e.add(watts: 20, time: 2), 30 / 3600, accuracy: 0.0000001)
        let value = e.wattHours
        _ = e.add(watts: nil, time: 3)
        _ = e.add(watts: 50, time: 4)
        XCTAssertEqual(e.wattHours, value)
        _ = e.add(watts: 100, time: 40)
        XCTAssertEqual(e.wattHours, value)
    }
    func testTemperatureAndRateUnits() {
        let u = DisplayUnits(fahrenheit: true, bits: true)
        XCTAssertEqual(u.value(0, unit: .celsius), 32)
        XCTAssertEqual(u.value(125000, unit: .bytesPerSecond), 1000000)
        XCTAssertEqual(u.format(nil, unit: .celsius), "—")
        XCTAssertTrue(u.format(125000, unit: .bytesPerSecond).contains("Mbit/s"))
    }
    func testSMCDecodingSignedFloatFanAndZero() {
        let signed: [UInt8] = [0xff, 0x80]
        XCTAssertEqual(PulseSMCDecode("sp78", signed, 2), -0.5)
        let fan: [UInt8] = [0x1f, 0x40]
        XCTAssertEqual(PulseSMCDecode("fpe2", fan, 2), 2000)
        let zero: [UInt8] = [0, 0]
        XCTAssertEqual(PulseSMCDecode("fpe2", zero, 2), 0)
        var float: Float = 42.25
        let bytes = withUnsafeBytes(of: &float) { Array($0) }
        XCTAssertEqual(PulseSMCDecode("flt ", bytes, 4), 42.25)
        XCTAssertTrue(PulseSMCDecode("????", zero, 2).isNaN)
    }
    func testNVMeFullWidthLittleEndian() {
        var bytes = [UInt8](repeating: 0, count: 16)
        bytes[0] = 1
        bytes[8] = 1
        XCTAssertEqual(PulseUInt128Decode(bytes), pow(2, 64) + 1)
    }
    func testAPFSParserKeepsSharedPoolSeparate() throws {
        let fixture: [String: Any] = [
            "Containers": [
                [
                    "ContainerReference": "disk3", "CapacityCeiling": 1000, "CapacityFree": 300,
                    "PhysicalStores": [["DeviceIdentifier": "disk0s2"]],
                    "Volumes": [
                        ["DeviceIdentifier": "disk3s1", "Name": "System", "CapacityInUse": 100],
                        ["DeviceIdentifier": "disk3s2", "Name": "Data", "CapacityInUse": 550],
                    ],
                ]
            ]
        ]
        let data = try PropertyListSerialization.data(
            fromPropertyList: fixture, format: .xml, options: 0)
        let result = StorageTopology.parse(data)
        XCTAssertEqual(result?.count, 1)
        XCTAssertEqual(result?.first?.capacity, 1000)
        XCTAssertEqual(result?.first?.volumes.count, 2)
        XCTAssertNil(StorageTopology.parse(Data("invalid".utf8)))
    }
    func testAvailabilityAndFreshness() {
        let date = Date(timeIntervalSince1970: 100)
        var m = Metric(
            "a", "Sensor", .cpu, .percent, source: "test", value: 0, status: .live, sampledAt: date,
            freshness: 5)
        XCTAssertEqual(m.effectiveStatus(at: date), .live)
        XCTAssertEqual(m.effectiveStatus(at: date.addingTimeInterval(6)), .stale)
        m.value = nil
        m.status = .permission
        XCTAssertEqual(m.effectiveStatus(at: date), .permission)
    }
    func testWeightedStatistics() {
        let points = [
            HistoryPoint(date: Date(), value: 10, minimum: 2, maximum: 12, weight: 1, segment: 0),
            HistoryPoint(date: Date(), value: 20, minimum: 18, maximum: 30, weight: 3, segment: 0),
        ]
        let stats = HistoryStatistics(points: points)
        XCTAssertEqual(stats.average!, 17.5)
        XCTAssertEqual(stats.minimum, 2)
        XCTAssertEqual(stats.maximum, 30)
    }
    private func directory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(
            "PulseTest-" + UUID().uuidString)
    }
    private func snapshot(_ date: Date, _ value: Double?, status: CollectionStatus = .live)
        -> Snapshot
    {
        var s = Snapshot()
        s.date = date
        s.metrics = [
            Metric(
                "test", "Quoted \"sensor\"", .cpu, .percent, source: "test", value: value,
                status: status, sampledAt: date, freshness: 10)
        ]
        return s
    }
    func testHistoryPersistenceAndExports() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HistoryStore(directory: dir), base = Date().addingTimeInterval(-10)
        await store.record(snapshot(base, 10))
        await store.record(snapshot(base.addingTimeInterval(2), 30))
        await store.checkpoint()
        let second = HistoryStore(directory: dir)
        let points = await second.points(
            id: "test", window: .minute, now: base.addingTimeInterval(3))
        let stats = HistoryStatistics(points: points)
        XCTAssertEqual(stats.minimum, 10)
        XCTAssertEqual(stats.maximum, 30)
        XCTAssertEqual(stats.average!, 20, accuracy: 0.01)
        let m = snapshot(base, 10).metrics
        let csv = try await store.export(metrics: m, window: .minute, json: false)
        XCTAssertTrue(String(decoding: csv, as: UTF8.self).contains("\"Quoted \"\"sensor\"\"\""))
        let data = try await store.export(metrics: m, window: .minute, json: true)
        XCTAssertNoThrow(try JSONSerialization.jsonObject(with: data))
        // Clear only this isolated fixture store: both committed and pending history
        // must disappear, and later checkpointing must not restore pre-clear samples.
        await store.record(snapshot(base.addingTimeInterval(3), 90))
        await store.clear()
        await store.checkpoint()
        let cleared = await second.points(
            id: "test", window: .minute, now: base.addingTimeInterval(4))
        XCTAssertTrue(cleared.isEmpty)
        await store.record(snapshot(base.addingTimeInterval(5), 40))
        await store.checkpoint()
        let restarted = await second.points(
            id: "test", window: .minute, now: base.addingTimeInterval(6))
        XCTAssertEqual(restarted.count, 1)
        XCTAssertEqual(restarted.first?.value, 40)
        XCTAssertEqual(HistoryStatistics(points: restarted).coverage, 0)
    }
    func testMissingSamplesPreserveGap() async {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HistoryStore(directory: dir), base = Date().addingTimeInterval(-10)
        await store.record(snapshot(base, 10))
        await store.record(snapshot(base.addingTimeInterval(1), nil, status: .unavailable))
        await store.record(snapshot(base.addingTimeInterval(2), 20))
        let points = await store.points(
            id: "test", window: .minute, now: base.addingTimeInterval(3))
        XCTAssertEqual(Set(points.map(\.segment)).count, 2)
        XCTAssertEqual(HistoryStatistics(points: points).coverage, 0)
    }
    func testDamagedPersistenceRecovery() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("damaged database".utf8).write(to: dir.appendingPathComponent("history-v1.sqlite"))
        let store = HistoryStore(directory: dir)
        let issue = await store.issue
        XCTAssertTrue(issue?.contains("damaged") == true)
        await store.record(snapshot(Date(), 12))
        await store.flush()
        let points = await store.points(id: "test", window: .minute)
        XCTAssertFalse(points.isEmpty)
    }
    func testHistoryDownsamplingRetentionAndExtrema() async {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HistoryStore(directory: dir), now = Date(), old = now.addingTimeInterval(-1800)
        for i in 0..<80 {
            await store.record(snapshot(old.addingTimeInterval(Double(i)), i == 40 ? 99 : 10))
        }
        await store.record(snapshot(now, 12))
        let points = await store.points(id: "test", window: .hour, now: now.addingTimeInterval(1))
        XCTAssertEqual(HistoryStatistics(points: points).maximum, 99)
    }
    func testIsolatedSamplesSurviveCompactionAndLegacyRecovery() async throws {
        let dir = directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = HistoryStore(directory: dir), now = Date(), old = now.addingTimeInterval(-1800)
        await store.record(snapshot(old, 48.85))
        await store.record(snapshot(now, 0))
        await store.checkpoint()
        var points = await store.points(id: "test", window: .hour, now: now.addingTimeInterval(1))
        XCTAssertEqual(points.first?.value, 48.85)
        XCTAssertEqual(points.first?.weight, 0)
        XCTAssertEqual(points.last?.value, 0)
        XCTAssertEqual(points.last?.weight, 0)
        XCTAssertNil(HistoryStatistics(points: points).average)
        // Reproduce the previous compacted representation in this fixture only.
        var db: OpaquePointer?
        XCTAssertEqual(
            sqlite3_open(dir.appendingPathComponent("history-v1.sqlite").path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        XCTAssertEqual(
            sqlite3_exec(db, "UPDATE history SET v=0 WHERE res=1 AND duration=0", nil, nil, nil),
            SQLITE_OK)
        points = await store.points(id: "test", window: .hour, now: now.addingTimeInterval(1))
        XCTAssertEqual(points.first?.value, 48.85)
        XCTAssertEqual(points.first?.minimum, 48.85)
        XCTAssertEqual(points.first?.maximum, 48.85)
        let data = try await store.export(
            metrics: snapshot(now, 0).metrics, window: .hour, json: true)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let export = try decoder.decode(HistoryExport.self, from: data)
        XCTAssertEqual(export.history["test"]?.first?.value, 48.85)
    }
}
