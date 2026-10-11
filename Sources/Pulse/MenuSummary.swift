import AppKit
import PulseCore

/// MenuBarExtra can remeasure a Text label as its string changes. A template
/// canvas has a constant width and explicit symbol/baseline positions instead.
@MainActor final class MenuSummaryRenderer {
    private var previousKey = ""
    private var previousImage: NSImage?
    static func width(for unit: MetricUnit) -> CGFloat {
        switch unit {
        case .percent: return 66
        case .bytes, .bytesPerSecond: return 132
        default: return 112
        }
    }
    static func text(_ metric: Metric, units: DisplayUnits, paused: Bool) -> String {
        guard !paused, metric.effectiveStatus() == .live else { return "—" }
        if metric.unit == .percent, let value = metric.value {
            return String(format: "%.0f%%", value)
        }
        return units.format(metric.value, unit: metric.unit, text: metric.text)
    }
    func image(metrics: [Metric], units: DisplayUnits, paused: Bool) -> NSImage {
        let strings = metrics.map { Self.text($0, units: units, paused: paused) }
        let key = zip(metrics, strings).map { $0.0.id + "|" + $0.1 }.joined(separator: ";")
        if key == previousKey, let image = previousImage { return image }
        let width =
            metrics.isEmpty ? 26 : metrics.reduce(CGFloat(0)) { $0 + Self.width(for: $1.unit) }
        let image = NSImage(size: NSSize(width: width, height: 22), flipped: false) { rect in
            let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            let style = NSMutableParagraphStyle()
            style.alignment = .right
            style.lineBreakMode = .byTruncatingTail
            var x: CGFloat = 0
            if metrics.isEmpty {
                NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "Pulse")?
                    .draw(in: NSRect(x: 5, y: 4, width: 16, height: 14))
            }
            for (metric, string) in zip(metrics, strings) {
                let cellWidth = Self.width(for: metric.unit)
                let symbol = metric.id == "cpu.utilization" ? "cpu" : metric.category.symbol
                NSImage(systemSymbolName: symbol, accessibilityDescription: metric.name)?.draw(
                    in: NSRect(x: x + 4, y: 4, width: 15, height: 14))
                (string as NSString).draw(
                    in: NSRect(x: x + 23, y: 3, width: cellWidth - 28, height: 17),
                    withAttributes: [
                        .font: font, .foregroundColor: NSColor.black, .paragraphStyle: style,
                    ])
                x += cellWidth
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription =
            metrics.isEmpty
            ? "Pulse"
            : zip(metrics, strings).map { $0.0.name + ": " + $0.1 }.joined(separator: ", ")
        previousKey = key
        previousImage = image
        return image
    }
}
