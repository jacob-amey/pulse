import XCTest
import Accessibility
@testable import PulseCore
@testable import Pulse

final class AccessibleHistoryTests: XCTestCase {
    @MainActor func testChartDescriptorPreservesGapsExtremaUnitsAndTime() throws {
        let base = Date(timeIntervalSince1970: 100)
        let points = [
            HistoryPoint(date: base, value: 20, minimum: 18, maximum: 23, weight: 2, segment: 0),
            HistoryPoint(
                date: base.addingTimeInterval(10), value: 30, minimum: 28, maximum: 35, weight: 1,
                segment: 1),
        ]
        let history = AccessibleHistory(
            name: "Temperature", unit: .celsius, units: DisplayUnits(fahrenheit: true),
            points: points, timeRange: base...base.addingTimeInterval(60), displayedRange: 32...212,
            paused: true)
        let descriptor = history.makeChartDescriptor()
        XCTAssertEqual(descriptor.series.count, 2)
        XCTAssertEqual(descriptor.series.map { $0.dataPoints.count }, [1, 1])
        let series = try XCTUnwrap(descriptor.series.first)
        let sample = try XCTUnwrap(series.dataPoints.first)
        let label = try XCTUnwrap(sample.label)
        XCTAssertTrue(label.contains("68.0 °F"))
        XCTAssertTrue(label.contains("minimum 64.4 °F"))
        let summary = try XCTUnwrap(descriptor.summary)
        XCTAssertTrue(summary.contains("time-weighted average"))
        XCTAssertTrue(summary.contains("paused"))
        let axis = try XCTUnwrap(descriptor.yAxis)
        XCTAssertEqual(axis.valueDescriptionProvider(68), "68.0 °F")
        let time = try XCTUnwrap(descriptor.xAxis as? AXNumericDataAxisDescriptor)
        XCTAssertEqual(
            time.valueDescriptionProvider(100), base.formatted(date: .abbreviated, time: .standard))
    }
    @MainActor func testEmptyDescriptorDoesNotAnnounceAZeroReading() {
        let now = Date()
        let history = AccessibleHistory(
            name: "GPU", unit: .percent, units: DisplayUnits(), points: [],
            timeRange: now.addingTimeInterval(-60)...now, displayedRange: 0...100, paused: false)
        let descriptor = history.makeChartDescriptor()
        XCTAssertTrue(descriptor.series.isEmpty)
        XCTAssertEqual(descriptor.summary, "No recorded numerical samples in this history window.")
    }
}
