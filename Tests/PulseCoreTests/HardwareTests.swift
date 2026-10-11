import XCTest
@testable import PulseCore

// These tests read the current Mac. They are separately identified from parser/history fixtures.
final class HardwareTests: XCTestCase {
    func testCurrentMacWakeRecoveryAndNormalizedCPU() async throws {
        let collector = TelemetryCollector()
        let first = await collector.sample(includeProcesses: false)
        XCTAssertEqual(first.metric("cpu.utilization")?.status, .collecting)
        XCTAssertNil(first.metric("storage.read")?.value)
        XCTAssertNil(first.metric("storage.write")?.value)
        XCTAssertEqual(first.metric("wifi.ssid")?.status, .permission)
        XCTAssertTrue(first.metric("wifi.ssid")?.permission.contains("Location") == true)
        XCTAssertNil(first.metric("wifi.ssid")?.value)
        XCTAssertEqual(first.metric("advanced.powermetrics")?.status, .blocked)
        XCTAssertNil(first.metric("advanced.powermetrics")?.value)
        XCTAssertTrue(
            first.metrics.allSatisfy { !$0.meaning.isEmpty },
            "Every registered reading must explain its meaning or explicit limitation")
        if let battery = first.metric("battery.percent"), battery.status == .live {
            XCTAssertTrue(battery.derived)
        }
        try await Task.sleep(for: .seconds(1))
        _ = await collector.sample(includeProcesses: false)
        try await Task.sleep(for: .seconds(1))
        let second = await collector.sample(includeProcesses: false)
        let busy = try XCTUnwrap(second.metric("cpu.utilization")?.value)
        XCTAssertGreaterThanOrEqual(busy, 0)
        XCTAssertLessThanOrEqual(busy, 100)
        let sum = ["cpu.user", "cpu.system", "cpu.idle"].compactMap { second.metric($0)?.value }
            .reduce(0, +)
        XCTAssertEqual(sum, 100, accuracy: 0.0001)
        for direction in ["read", "write"] {
            let rates = second.metrics.filter {
                $0.id.hasPrefix("storage.io.") && $0.id.hasSuffix("." + direction)
                    && $0.meaning.contains("Physical interconnect")
            }.compactMap(\.value)
            if !rates.isEmpty {
                let aggregate = try XCTUnwrap(second.metric("storage." + direction)?.value)
                XCTAssertEqual(aggregate, rates.reduce(0, +), accuracy: 0.001)
            }
        }
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
            for id in ["power.cpu.legacy", "power.memory.DRAM0", "power.ane.ANE0"] {
                XCTAssertNil(
                    second.metric(id)?.value, "Unreliable legacy energy must not become valid power"
                )
                XCTAssertNil(
                    second.metric(id + ".energy"), "Unreliable legacy energy must not be integrated"
                )
            }
        }
        await collector.resetAfterWake()
        let reset = await collector.sample(includeProcesses: false)
        XCTAssertEqual(reset.metric("cpu.utilization")?.status, .collecting)
        XCTAssertNil(reset.metric("network.download")?.value)
        try await Task.sleep(for: .seconds(1))
        _ = await collector.sample(includeProcesses: false)
        try await Task.sleep(for: .seconds(1))
        let recovered = await collector.sample(includeProcesses: false)
        XCTAssertEqual(recovered.metric("cpu.utilization")?.status, .live)
        XCTAssertTrue(
            recovered.metrics.filter { $0.status == .live && $0.value != nil }.allSatisfy {
                $0.value!.isFinite
            })
        await collector.close()
    }
}
