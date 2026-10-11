import XCTest
import AppKit
import PulseCore
@testable import Pulse

final class MenuLayoutTests: XCTestCase {
    @MainActor func testPercentageCanvasDoesNotResizeOrClip() async {
        let renderer = MenuSummaryRenderer(),
            font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        for value in [0.0, 1, 9, 10, 99, 100] {
            let metric = Metric(
                "cpu.utilization", "CPU", .cpu, .percent, source: "test fixture", value: value,
                status: .live, sampledAt: Date())
            let image = renderer.image(metrics: [metric], units: DisplayUnits(), paused: false)
            XCTAssertEqual(image.size, NSSize(width: 66, height: 22))
            let text = MenuSummaryRenderer.text(metric, units: DisplayUnits(), paused: false)
            XCTAssertLessThanOrEqual(
                (text as NSString).size(withAttributes: [.font: font]).width, 66 - 28)
        }
    }
    @MainActor func testDecimalsMultiplePinsUnitsAndUnavailablePresentation() async {
        let renderer = MenuSummaryRenderer(),
            font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        for value in [0.0, 0.1, 9.9, 10, 99.9, 100, 999.9] {
            var metric = Metric(
                "power.test", "Power", .power, .watts, source: "test fixture", value: value,
                status: .live, sampledAt: Date())
            let text = MenuSummaryRenderer.text(metric, units: DisplayUnits(), paused: false)
            XCTAssertLessThanOrEqual(
                (text as NSString).size(withAttributes: [.font: font]).width, 112 - 28)
            XCTAssertEqual(
                renderer.image(metrics: [metric, metric], units: DisplayUnits(), paused: false).size
                    .width, 224)
            metric.status = .unavailable
            XCTAssertEqual(
                MenuSummaryRenderer.text(metric, units: DisplayUnits(), paused: false), "—")
        }
    }
}
