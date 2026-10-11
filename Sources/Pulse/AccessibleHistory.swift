import SwiftUI
import Accessibility
import PulseCore

/// Native audio-graph metadata uses the same bounded bins and gaps as the plot.
/// Numeric timestamp axes keep this compatible with the macOS 14 SDK surface.
struct AccessibleHistory: AXChartDescriptorRepresentable {
    let name: String
    let unit: MetricUnit
    let units: DisplayUnits
    let points: [HistoryPoint]
    let timeRange: ClosedRange<Date>
    let displayedRange: ClosedRange<Double>
    let paused: Bool

    var summary: String {
        guard !points.isEmpty else {
            return "No recorded numerical samples in this history window."
        }
        let stats = HistoryStatistics(points: points)
        return
            "Historical readings. Minimum \(units.format(stats.minimum,unit:unit)), maximum \(units.format(stats.maximum,unit:unit)), time-weighted average \(units.format(stats.average,unit:unit)). Recorded coverage \(units.format(stats.coverage,unit:.seconds)). Separate series preserve missing intervals.\(paused ? " Current monitoring is paused.":"")"
    }
    func makeChartDescriptor() -> AXChartDescriptor {
        let x = AXNumericDataAxisDescriptor(
            title: "Sample time",
            range: timeRange.lowerBound
                .timeIntervalSince1970...timeRange.upperBound.timeIntervalSince1970,
            gridlinePositions: []
        ) { stamp in
            Date(timeIntervalSince1970: stamp).formatted(date: .abbreviated, time: .standard)
        }
        let displayUnits = units, metricUnit = unit
        let y = AXNumericDataAxisDescriptor(
            title: name, range: displayedRange, gridlinePositions: []
        ) { value in
            let raw =
                metricUnit == .celsius && displayUnits.fahrenheit
                ? (value - 32) * 5 / 9
                : metricUnit == .bytesPerSecond && displayUnits.bits ? value / 8 : value
            return displayUnits.format(raw, unit: metricUnit)
        }
        let groups = Dictionary(grouping: points, by: \.segment)
        let series = groups.keys.sorted().map { segment in
            AXDataSeriesDescriptor(
                name: "Recorded mean · coverage segment \(segment)", isContinuous: true,
                dataPoints: (groups[segment] ?? []).map { point in
                    AXDataPoint(
                        x: point.date.timeIntervalSince1970,
                        y: units.value(point.value, unit: unit),
                        label:
                            "\(point.date.formatted(date:.abbreviated,time:.standard)), mean \(units.format(point.value,unit:unit)), minimum \(units.format(point.minimum,unit:unit)), maximum \(units.format(point.maximum,unit:unit))"
                    )
                })
        }
        return AXChartDescriptor(
            title: name + " history", summary: summary, xAxis: x, yAxis: y, additionalAxes: [],
            series: series)
    }
    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let next = makeChartDescriptor()
        descriptor.title = next.title
        descriptor.summary = next.summary
        descriptor.xAxis = next.xAxis
        descriptor.yAxis = next.yAxis
        descriptor.series = next.series
    }
}
