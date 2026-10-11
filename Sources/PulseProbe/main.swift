import Foundation
import PulseCore
import HardwareBridge

@main struct Probe {
    static func main() async throws {
        let args = CommandLine.arguments
        if args.contains("--research") {
            let smc = PulseSMCOpen(), report = PulseReportOpen()
            defer {
                PulseSMCClose(smc)
                PulseReportClose(report)
            }
            let smcRows = PulseSMCDiscover(smc) as? [[String: Any]] ?? [],
                hidRows = PulseHIDRead() as? [[String: Any]] ?? [],
                nvmeRows = PulseNVMeRead() as? [[String: Any]] ?? []
            _ = PulseReportRead(report)
            try await Task.sleep(for: .seconds(1))
            let reports = PulseReportRead(report) as? [[String: Any]] ?? []
            let data = try JSONSerialization.data(
                withJSONObject: [
                    "smc": smcRows, "hid": hidRows, "nvme": nvmeRows, "reports": reports,
                ], options: [.prettyPrinted, .sortedKeys])
            print(String(decoding: data, as: UTF8.self))
            return
        }
        let seconds =
            args.firstIndex(of: "--seconds").flatMap { i in
                args.count > i + 1 ? Int(args[i + 1]) : nil
            } ?? 12
        let destination = args.firstIndex(of: "--out").flatMap { i in
            args.count > i + 1 ? args[i + 1] : nil
        }
        let collector = TelemetryCollector()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        var lines: [String] = []
        for i in 0..<seconds {
            let sample = await collector.sample()
            lines.append(String(decoding: try encoder.encode(sample), as: UTF8.self))
            if i < seconds - 1 { try await Task.sleep(for: .seconds(1)) }
        }
        let data = Data((lines.joined(separator: "\n") + "\n").utf8)
        if let destination {
            try data.write(to: URL(fileURLWithPath: destination))
        } else {
            print(String(decoding: data, as: UTF8.self))
        }
    }
}
