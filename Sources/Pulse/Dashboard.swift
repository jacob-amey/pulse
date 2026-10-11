import SwiftUI
import PulseCore
import Charts

struct Dashboard: View {
    @Bindable var store: PulseStore
    @State private var detail: Metric?
    @State private var customizing = false
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg").font(.title2).foregroundStyle(.teal)
                        .accessibilityHidden(true)
                    Text("Pulse").font(.title2.weight(.semibold))
                    Text("1.0").font(.caption).foregroundStyle(.secondary)
                }.padding(20)
                List(selection: $store.selection) {
                    ForEach(PulsePage.names, id: \.self) { page in
                        Label(page, systemImage: PulsePage.symbol(page)).tag(page)
                    }
                }.listStyle(.sidebar)
                Divider()
                HStack {
                    Image(systemName: store.paused ? "pause.circle" : "checkmark.circle")
                    Text(store.paused ? "Monitoring paused" : "On-device monitoring").font(.caption)
                }.foregroundStyle(.secondary).padding(16)
            }.navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 250)
        } detail: {
            VStack(spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.selection).font(.largeTitle.weight(.semibold))
                        Text(headerSubtitle).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 5) {
                        Label(
                            store.paused
                                ? "Paused" : store.hasReadings ? "Monitoring" : "Collecting",
                            systemImage: store.paused ? "pause.circle.fill" : "waveform.path"
                        ).font(.caption.weight(.medium)).foregroundStyle(
                            store.paused ? Color.secondary : Color.teal)
                        Text(store.sampleDate, style: .time).font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary).accessibilityLabel("Last update")
                            .accessibilityValue(
                                store.sampleDate.formatted(date: .omitted, time: .standard))
                    }
                }.padding(.horizontal, 26).padding(.vertical, 20)
                Divider()
                OperationMessage(store: store)
                if let issue = store.historyIssue {
                    Text(issue).font(.caption).foregroundStyle(.orange).padding(8)
                }
                Group {
                    if store.selection == "Overview" {
                        OverviewView(store: store, onDetail: { detail = $0 })
                    } else if store.selection == "Processes" {
                        ProcessesView(store: store)
                    } else if store.selection == "All Sensors" {
                        SensorsView(store: store, category: nil, onDetail: { detail = $0 })
                    } else if let category = PulseCore.Category(rawValue: store.selection) {
                        CategoryView(store: store, category: category, onDetail: { detail = $0 })
                            .id(category)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }.background(Color(nsColor: .windowBackgroundColor))
                .toolbar {
                    ToolbarItem {
                        Button {
                            store.paused.toggle()
                        } label: {
                            Image(systemName: store.paused ? "play" : "pause")
                        }.help(store.paused ? "Resume monitoring" : "Pause monitoring")
                            .accessibilityLabel(
                                store.paused ? "Resume monitoring" : "Pause monitoring")
                    }
                    ToolbarItem {
                        Menu {
                            Button("History as CSV…") {
                                store.saveExport(metrics: exportMetrics, json: false)
                            }
                            Button("History as JSON…") {
                                store.saveExport(metrics: exportMetrics, json: true)
                            }
                            Divider()
                            Button("Diagnostics…") {
                                store.saveExport(metrics: [], json: true, diagnostic: true)
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }.help("Export recorded history").accessibilityLabel(
                            "Export history or diagnostics")
                    }
                    ToolbarItem {
                        Button {
                            customizing = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }.help("Customize Overview and menu bar").accessibilityLabel(
                            "Customize Overview and menu bar"
                        ).keyboardShortcut("j", modifiers: .command)
                    }
                    ToolbarItem {
                        SettingsLink { Image(systemName: "gearshape") }.help("Pulse Settings")
                            .accessibilityLabel("Pulse Settings")
                    }
                }
        }.sheet(isPresented: $customizing) { CustomizationView(store: store) }.sheet(item: $detail)
        { metric in SensorDetail(store: store, id: metric.id) }
    }
    private var exportMetrics: [Metric] {
        if let category = PulseCore.Category(rawValue: store.selection) {
            return store.metrics.filter { $0.category == category }
        }
        return store.metrics
    }
    private var headerSubtitle: String {
        if store.selection == "Overview" && !store.hasReadings {
            return "Verifying readings on this Mac…"
        }
        if store.selection == "Overview" {
            return
                "\(store.formatted("hardware.chip")) · \(store.formatted("memory.total")) · \(store.formatted("hardware.model"))"
        }
        if store.selection == "Processes" {
            return "CPU uses one core as 100%. A multithreaded process can exceed 100%."
        }
        if store.selection == "All Sensors" {
            return "Verified readings available on this Mac, with source and collection state."
        }
        return "Real measurements · select a sensor to inspect its history and source."
    }
}
struct OverviewView: View {
    @Bindable var store: PulseStore
    let onDetail: (Metric) -> Void
    private var cards: [OverviewCardSpec] {
        store.configuration.order.filter {
            !store.configuration.hidden.contains($0) && store.supportedIDs.contains($0)
        }.compactMap { id in
            OverviewCardSpec.defaults.first { $0.id == id }
                ?? store.metric(id).map {
                    .init(
                        id: $0.id, title: $0.name, symbol: $0.category.symbol,
                        category: $0.category.rawValue, support: [], accent: .teal)
                }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.shield").font(.title2).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(conditionTitle).font(.headline)
                        Text(
                            "Uptime \(store.formatted("hardware.uptime")) · \(store.formatted("hardware.powerMode"))"
                        ).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.padding(16).background(
                    Color.accentColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
                if store.supportedIDs.isEmpty {
                    ContentUnavailableView(
                        "Verifying your Mac’s readings", systemImage: "waveform.path",
                        description: Text(
                            "Separate samples confirm access, units, and freshness before readings become available."
                        ))
                } else if cards.isEmpty {
                    ContentUnavailableView(
                        "Your Overview is clear", systemImage: "square.grid.2x2",
                        description: Text("Use Customize in the toolbar to restore hidden blocks."))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 245), spacing: 16)], spacing: 16) {
                    ForEach(cards) { spec in
                        MetricCard(store: store, spec: spec, onDetail: onDetail)
                    }
                }
                Text(
                    "Select a category for details, or inspect a reading for history and its source."
                ).font(.caption).foregroundStyle(.secondary)
            }.padding(24)
        }
    }
    private var conditionTitle: String {
        if store.paused { return "Monitoring is paused" }
        if !store.hasReadings { return "Collecting your Mac’s first readings…" }
        return
            "Thermal state: \(store.formatted("thermals.state")) · Memory pressure: \(store.formatted("memory.pressure"))"
    }
}
struct OverviewCardSpec: Identifiable {
    let id: String, title: String, symbol: String, category: String, support: [String],
        accent: Color
    static let defaults: [OverviewCardSpec] = [
        .init(
            id: "cpu.utilization", title: "CPU", symbol: "cpu", category: "CPU",
            support: ["cpu.user", "cpu.system"], accent: .teal),
        .init(
            id: "gpu.utilization", title: "GPU", symbol: "square.stack.3d.up", category: "GPU",
            support: ["gpu.temperature", "gpu.memoryUsed"], accent: .blue),
        .init(
            id: "memory.percent", title: "Memory", symbol: "memorychip", category: "Memory",
            support: ["memory.used", "memory.pressure"], accent: .purple),
        .init(
            id: "storage.percent", title: "Storage", symbol: "internaldrive", category: "Storage",
            support: ["storage.available", "storage.write"], accent: .orange),
        .init(
            id: "cpu.temperature", title: "Thermals", symbol: "thermometer.medium",
            category: "Thermals & Fans", support: ["thermals.state", "gpu.temperature"],
            accent: .pink),
        .init(
            id: "smc.F0Ac", title: "Fans", symbol: "fan", category: "Thermals & Fans",
            support: ["smc.F1Ac", "fans.count"], accent: .cyan),
        .init(
            id: "battery.percent", title: "Power & Battery", symbol: "battery.75percent",
            category: "Power & Battery", support: ["battery.state", "battery.health"],
            accent: .green),
        .init(
            id: "network.download", title: "Network", symbol: "network", category: "Network",
            support: ["network.upload", "network.primary"], accent: .indigo),
    ]
    @MainActor static func title(_ id: String, store: PulseStore) -> String {
        defaults.first { $0.id == id }?.title ?? store.metric(id)?.name ?? id
    }
}
struct MetricCard: View {
    @Bindable var store: PulseStore
    let spec: OverviewCardSpec, onDetail: (Metric) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button {
                    store.selection = spec.category
                } label: {
                    Label(spec.title, systemImage: spec.symbol).font(.headline)
                }.buttonStyle(.plain).accessibilityLabel("Open " + spec.title + " details")
                Spacer()
                if let metric = store.metric(spec.id),
                    store.paused || metric.effectiveStatus() != .live
                {
                    StatusView(status: store.paused ? .stale : metric.effectiveStatus())
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(store.formatted(spec.id)).font(.system(size: 30, weight: .semibold))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                Spacer()
                if let metric = store.metric(spec.id) {
                    Button {
                        onDetail(metric)
                    } label: {
                        Image(systemName: "info.circle")
                    }.buttonStyle(.plain).foregroundStyle(.secondary).help("Inspect \(metric.name)")
                        .accessibilityLabel("Inspect \(metric.name) history and source")
                }
            }
            Sparkline(
                points: store.trends[spec.id] ?? [], color: spec.accent,
                unit: store.metric(spec.id)?.unit ?? .count
            ).frame(height: 38).accessibilityLabel("Recent trend for \(spec.title)")
                .accessibilityValue(trendSummary)
            VStack(alignment: .leading, spacing: 4) {
                ForEach(spec.support.filter { store.supportedIDs.contains($0) }, id: \.self) { id in
                    HStack {
                        Text(store.metric(id)?.name ?? "Collecting").lineLimit(1)
                        Spacer()
                        Text(store.formatted(id)).monospacedDigit().lineLimit(1)
                    }.frame(maxWidth: .infinity).font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(18).frame(maxWidth: .infinity, minHeight: 185, alignment: .topLeading)
            .background(
                Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13)
            ).overlay(
                RoundedRectangle(cornerRadius: 13).stroke(.primary.opacity(0.07), lineWidth: 1)
            )
            .contextMenu {
                Button("Hide Block") { store.hideBlock(spec.id) }
                Button("Move Earlier") {
                    store.configuration.move(
                        spec.id, by: -1,
                        among: store.supportedIDs.subtracting(store.configuration.hidden))
                }
                Button("Move Later") {
                    store.configuration.move(
                        spec.id, by: 1,
                        among: store.supportedIDs.subtracting(store.configuration.hidden))
                }
                Button(
                    store.configuration.menuItems.contains(spec.id)
                        ? "Remove from Menu Bar" : "Pin to Menu Bar"
                ) { store.toggleMenuPin(spec.id) }
            }
    }
    private var trendSummary: String {
        let points = store.trends[spec.id] ?? []
        guard let first = points.first, let last = points.last else {
            return "No recent recorded samples."
        }
        let unit = store.metric(spec.id)?.unit ?? .count
        return
            "Recorded from \(first.date.formatted(date:.omitted,time:.standard)) to \(last.date.formatted(date:.omitted,time:.standard)). Minimum \(store.units.format(points.map(\.value).min(),unit:unit)), maximum \(store.units.format(points.map(\.value).max(),unit:unit)), latest recorded value \(store.units.format(last.value,unit:unit))."
    }
}
struct StatusView: View {
    let status: CollectionStatus
    var body: some View {
        Label(status.rawValue, systemImage: status.symbol).font(.system(size: 10, weight: .medium))
            .foregroundStyle(status == .live ? Color.teal : Color.secondary).lineLimit(1).help(
                status.rawValue)
    }
}
struct Sparkline: View {
    let points: [TrendSample], color: Color, unit: MetricUnit
    var body: some View {
        Canvas { context, size in
            guard points.count > 1, let first = points.first, let last = points.last else { return }
            let low = unit == .percent ? 0 : points.map(\.value).min() ?? 0,
                high = unit == .percent ? 100 : points.map(\.value).max() ?? 1,
                range = max(high - low, high * 0.03, 0.1),
                seconds = max(last.date.timeIntervalSince(first.date), 1)
            var path = Path()
            var previous: TrendSample?
            for p in points {
                let x = p.date.timeIntervalSince(first.date) / seconds * size.width,
                    y = size.height - ((p.value - low) / range) * (size.height - 6) - 3
                let point = CGPoint(x: x, y: y)
                if previous == nil || p.segment != previous!.segment
                    || p.date.timeIntervalSince(previous!.date) > 35
                {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
                previous = p
            }
            context.stroke(
                path, with: .color(color),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
    }
}
struct CategoryView: View {
    @Bindable var store: PulseStore
    let category: PulseCore.Category, onDetail: (Metric) -> Void
    @State private var focused = ""
    private var choices: [Metric] {
        store.availableMetrics.filter {
            $0.category == category || (category == .thermals && $0.unit == .celsius)
        }
    }
    private func selectSupportedReading() {
        if !choices.contains(where: { $0.id == focused }) {
            focused =
                choices.contains(where: { $0.id == primary }) ? primary : choices.first?.id ?? ""
        }
    }
    private var primary: String {
        switch category {
        case .cpu: return "cpu.utilization"
        case .gpu: return "gpu.utilization"
        case .memory: return "memory.used"
        case .storage: return "storage.read"
        case .network: return "network.download"
        case .thermals: return "cpu.temperature"
        case .power: return "battery.percent"
        case .hardware: return "hardware.uptime"
        }
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                if category == .memory { MemorySummary(store: store) }
                HStack {
                    Picker("History reading", selection: $focused) {
                        ForEach(choices) { m in Text(m.name).tag(m.id) }
                    }.frame(maxWidth: 400)
                    Spacer()
                    HistoryWindowPicker(store: store)
                }
                if let metric = store.metric(focused), store.supportedIDs.contains(metric.id) {
                    HistoryPanel(store: store, metric: metric)
                } else {
                    ContentUnavailableView(
                        store.supportedIDs.isEmpty
                            ? "Verifying readings" : "No verified readings in this category",
                        systemImage: category.symbol,
                        description: Text(
                            "Only measurements confirmed on this Mac appear here. Diagnostics explain access and hardware limitations."
                        ))
                }
                if category == .cpu { CoreGrid(store: store) }
                if category == .storage {
                    VolumesView(
                        volumes: store.volumes, containers: store.containers, units: store.units)
                }
                if category == .network {
                    InterfacesView(interfaces: store.interfaces, units: store.units)
                }
                if category == .memory {
                    Text(
                        "Used memory includes compressed physical storage and excludes reclaimable file/purgeable pages. Active, inactive, and cached categories overlap; the cards are not a stacked total. Available is derived, and reported memory pressure is shown separately."
                    ).font(.caption).foregroundStyle(.secondary)
                }
                if category == .gpu {
                    Text(
                        "GPU memory shares physical RAM on Apple Silicon. Driver activity, hardware active residency, and scheduler utilization have different meanings and sampling windows. Neural Engine counters appear only when their scope and units can be verified."
                    ).font(.caption).foregroundStyle(.secondary)
                }
                if category == .power {
                    Text(
                        "Positive battery power means charging; negative means discharge. Adapter capacity and component power are distinct from system consumption. No wall-outlet reading is inferred. Session energy excludes missing intervals."
                    ).font(.caption).foregroundStyle(.secondary)
                }
                if category == .thermals {
                    Text(
                        "Temperature sensors are hardware readings. macOS thermal state is a separate pressure classification. Unmapped sensor locations retain their raw identifiers under Other sensors. Pulse never changes fans or hardware settings."
                    ).font(.caption).foregroundStyle(.secondary)
                }
                if category == .cpu || category == .memory {
                    TopProcesses(store: store, memory: category == .memory)
                }
                Text("Verified readings").font(.headline)
                ForEach(store.availableMetrics.filter { $0.category == category }) { metric in
                    SensorLine(store: store, metric: metric, onDetail: onDetail)
                }
            }.padding(24)
        }.onAppear { selectSupportedReading() }.onChange(of: store.supportedIDs) { _, _ in
            selectSupportedReading()
        }
    }
}
struct HistoryWindowPicker: View {
    @Bindable var store: PulseStore
    var body: some View {
        Picker("History window", selection: $store.window) {
            ForEach(HistoryWindow.allCases) { w in Text(w.label).tag(w) }
        }.frame(width: 220)
    }
}
struct HistoryPanel: View {
    @Bindable var store: PulseStore
    let metric: Metric
    @State private var points: [HistoryPoint] = []
    @State private var inspected: Date?
    @State private var chartTime = Date()
    @State private var scale: ClosedRange<Double> = 0...100
    @State private var scaleKey = ""
    @State private var showSamples = false
    @State private var selectedSamples = Set<Double>()
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            historyHeader
            if metric.value != nil || !points.isEmpty {
                historyChart
            } else if metric.text != nil {
                Text(
                    "This reading reports a state rather than a numerical value. Its current source and meaning appear in Sensor Details."
                ).font(.callout).foregroundStyle(.secondary).padding(.vertical, 20)
            } else {
                ContentUnavailableView(
                    metric.status.rawValue, systemImage: metric.status.symbol,
                    description: Text(
                        metric.limitation.isEmpty ? metric.meaning : metric.limitation)
                ).frame(height: 170)
            }
            historyStatistics
            Text(
                "Up to 240 recent bins show time-weighted means and their extrema. Gaps are not estimated. Select or drag in the chart, or expand Recorded Samples for keyboard access."
            ).font(.caption).foregroundStyle(.secondary)
            recordedSamples
        }.padding(18).background(
            Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12)
        )
        .task(
            id: metric.id + String(store.window.rawValue) + String(store.temperatureF)
                + String(store.transferBits) + String(store.paused) + String(store.dashboardVisible)
        ) {
            guard store.dashboardVisible, !store.paused else { return }
            let key =
                metric.id + String(store.window.rawValue) + String(store.temperatureF)
                + String(store.transferBits)
            if scaleKey != key {
                scale = initialScale()
                scaleKey = key
            }
            while !Task.isCancelled {
                let now = Date()
                let next = await store.history.points(id: metric.id, window: store.window, now: now)
                if Task.isCancelled { break }
                points = next
                chartTime = now
                expandScale(next)
                try? await Task.sleep(for: .seconds(store.window == .minute ? 1 : 2))
            }
        }
    }
    private var historyHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(metric.name).font(.headline)
                Text(store.units.format(metric: metric)).font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
            }
            Spacer()
            if store.paused || metric.effectiveStatus() != .live {
                StatusView(status: store.paused ? .stale : metric.effectiveStatus())
            }
            FavoriteToggle(store: store, metric: metric)
            Menu {
                Button(store.isOverviewVisible(metric.id) ? "Hide on Overview" : "Show on Overview")
                { store.togglePin(metric.id) }
                Button(
                    store.configuration.menuItems.contains(metric.id)
                        ? "Remove from Menu Bar" : "Pin to Menu Bar"
                ) { store.toggleMenuPin(metric.id) }.disabled(
                    !store.supportedIDs.contains(metric.id))
            } label: {
                Image(
                    systemName: store.isOverviewVisible(metric.id)
                        || store.configuration.menuItems.contains(metric.id) ? "pin.fill" : "pin")
            }.menuStyle(.borderlessButton).fixedSize().help("Choose Overview or menu-bar placement")
                .accessibilityLabel("Placement for \(metric.name)")
        }
    }
    private var historyChart: some View {
        Chart {
            ForEach(points) { p in
                AreaMark(
                    x: .value("Time", p.date),
                    yStart: .value("Minimum", store.units.value(p.minimum, unit: metric.unit)),
                    yEnd: .value("Maximum", store.units.value(p.maximum, unit: metric.unit)),
                    series: .value("Coverage segment", p.segment)
                ).foregroundStyle(.teal.opacity(0.12))
                LineMark(
                    x: .value("Time", p.date),
                    y: .value("Value", store.units.value(p.value, unit: metric.unit)),
                    series: .value("Coverage segment", p.segment)
                ).foregroundStyle(.teal).lineStyle(StrokeStyle(lineWidth: 1.8))
            }
            if let inspected, let p = nearest(inspected) {
                RuleMark(x: .value("Inspected time", p.date)).foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading) {
                        ChartInspectionLabel(
                            date: p.date, value: store.units.format(p.value, unit: metric.unit))
                    }
            }
        }.chartXScale(
            domain: chartTime.addingTimeInterval(-Double(store.window.rawValue))...chartTime
        ).chartYScale(domain: scale).chartXSelection(value: $inspected)
            .chartGesture { proxy in
                DragGesture(minimumDistance: 0).onChanged { proxy.selectXValue(at: $0.location.x) }
            }.chartYAxis {
                AxisMarks(position: .leading, values: axisValues) { axis in
                    AxisGridLine()
                    AxisTick()
                    AxisValueLabel {
                        if let value = axis.as(Double.self) {
                            Text(axisLabel(value)).font(.caption)
                        }
                    }
                }
            }.frame(height: 180).accessibilityLabel("\(metric.name) history, \(store.window.label)")
            .accessibilityChartDescriptor(
                AccessibleHistory(
                    name: metric.name, unit: metric.unit, units: store.units, points: points,
                    timeRange: chartTime.addingTimeInterval(
                        -Double(store.window.rawValue))...chartTime, displayedRange: scale,
                    paused: store.paused))
    }
    @ViewBuilder private var historyStatistics: some View {
        let stats = HistoryStatistics(points: points)
        HStack(spacing: 26) {
            stat("Minimum", stats.minimum)
            stat("Maximum", stats.maximum)
            stat("Average", stats.average)
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("Recorded coverage").font(.caption).foregroundStyle(.secondary)
                Text(store.units.format(stats.coverage, unit: .seconds)).font(
                    .callout.monospacedDigit())
            }
        }
    }
    @ViewBuilder private var recordedSamples: some View {
        if !points.isEmpty {
            DisclosureGroup("Recorded Samples", isExpanded: $showSamples) {
                if showSamples {
                    Table(points, selection: $selectedSamples) {
                        TableColumn("Time") { p in
                            Text(p.date.formatted(date: .abbreviated, time: .standard))
                                .monospacedDigit()
                        }
                        TableColumn("Mean") { p in
                            Text(store.units.format(p.value, unit: metric.unit)).monospacedDigit()
                        }
                        TableColumn("Minimum") { p in
                            Text(store.units.format(p.minimum, unit: metric.unit)).monospacedDigit()
                        }
                        TableColumn("Maximum") { p in
                            Text(store.units.format(p.maximum, unit: metric.unit)).monospacedDigit()
                        }
                    }.frame(height: 190).accessibilityLabel(
                        "Recorded historical samples for " + metric.name)
                }
            }
        }
    }
    private var axisValues: [Double] {
        (0...4).map { scale.lowerBound + Double($0) * (scale.upperBound - scale.lowerBound) / 4 }
    }
    private func initialScale() -> ClosedRange<Double> {
        if metric.unit == .percent { return 0...100 }
        if metric.unit == .bytes && metric.category == .memory {
            return 0...max(store.metric("memory.total")?.value ?? 1, 1)
        }
        if metric.unit == .celsius { return store.units.fahrenheit ? 32...212 : 0...100 }
        let value = store.units.value(metric.value ?? 1, unit: metric.unit)
        return min(0, value * 1.2)...max(1, value * 1.25)
    }
    private func expandScale(_ points: [HistoryPoint]) {
        let lo =
            points.map { store.units.value($0.minimum, unit: metric.unit) }.min()
            ?? scale.lowerBound
        let hi =
            points.map { store.units.value($0.maximum, unit: metric.unit) }.max()
            ?? scale.upperBound
        // The range only expands within an inspection session, avoiding axis pumping.
        if lo < scale.lowerBound || hi > scale.upperBound {
            scale = min(scale.lowerBound, lo * 1.1)...max(scale.upperBound, hi * 1.15)
        }
    }
    private func stat(_ title: String, _ v: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(store.units.format(v, unit: metric.unit)).font(.callout.monospacedDigit())
        }
    }
    private func nearest(_ date: Date) -> HistoryPoint? {
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }
    private func axisLabel(_ displayed: Double) -> String {
        let raw =
            metric.unit == .celsius && store.units.fahrenheit
            ? (displayed - 32) * 5 / 9
            : metric.unit == .bytesPerSecond && store.units.bits ? displayed / 8 : displayed
        return store.units.format(raw, unit: metric.unit)
    }
}
struct CoreGrid: View {
    @Bindable var store: PulseStore
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Logical core activity").font(.headline)
            Text(
                "\(store.formatted("cpu.performanceCores")) performance · \(store.formatted("cpu.efficiencyCores")) efficiency. Hardware-tier residency appears in the readings below."
            ).font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 95))], spacing: 12) {
                ForEach(
                    store.metrics.filter { $0.id.hasPrefix("cpu.core.") }.sorted {
                        $0.id.localizedStandardCompare($1.id) == .orderedAscending
                    }
                ) { m in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(m.name).font(.caption)
                        if m.effectiveStatus() == .live, let value = m.value {
                            ProgressView(value: value, total: 100).tint(.teal).accessibilityLabel(
                                m.name)
                        } else {
                            Text(m.effectiveStatus().rawValue).font(.caption).foregroundStyle(
                                .secondary)
                        }
                        Text(store.units.format(metric: m)).font(.caption.monospacedDigit())
                    }
                }
            }
        }
    }
}
struct SensorLine: View {
    @Bindable var store: PulseStore
    let metric: Metric, onDetail: (Metric) -> Void
    var body: some View {
        HStack {
            FavoriteToggle(store: store, metric: metric)
            Button {
                onDetail(metric)
            } label: {
                Text(metric.name).frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain)
            Text(store.units.format(metric: metric)).monospacedDigit().frame(
                width: 180, alignment: .trailing)
            Group {
                if store.paused || metric.effectiveStatus() != .live {
                    StatusView(status: store.paused ? .stale : metric.effectiveStatus())
                }
            }.frame(width: 140, alignment: .trailing)
        }.font(.callout).padding(.vertical, 7).padding(.horizontal, 12).background(
            .primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 6))
    }
}
struct VolumesView: View {
    let volumes: [VolumeReading], containers: [APFSContainerReading], units: DisplayUnits
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("APFS containers").font(.headline)
            ForEach(containers) { c in
                DisclosureGroup {
                    ForEach(c.volumes) { v in
                        HStack {
                            Text(v.name + " · " + v.id)
                            Spacer()
                            Text(units.format(v.used, unit: .bytes) + " allocated")
                                .monospacedDigit()
                        }.font(.caption)
                    }
                } label: {
                    HStack {
                        Text(c.device + " · stores " + c.physicalStores.joined(separator: ", "))
                        Spacer()
                        Text(
                            units.format(c.free, unit: .bytes) + " free / "
                                + units.format(c.capacity, unit: .bytes)
                        ).monospacedDigit()
                    }
                }.padding(8).background(
                    .primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 6))
            }
            Text("Mounted volumes").font(.headline)
            Text(
                "APFS volumes share their container’s free space. These capacities are shown per mount and never added together. APFS discovery uses Apple’s bounded read-only diskutil command once a minute."
            ).font(.caption).foregroundStyle(.secondary)
            ForEach(volumes) { v in
                HStack {
                    VStack(alignment: .leading) {
                        Text(v.path).lineLimit(1)
                        Text(v.device + " · " + v.fileSystem).font(.caption).foregroundStyle(
                            .secondary)
                    }
                    Spacer()
                    Text(
                        units.format(v.available, unit: .bytes) + " available / "
                            + units.format(v.total, unit: .bytes)
                    ).font(.caption.monospacedDigit())
                }.padding(8).background(
                    .primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }
}
struct InterfacesView: View {
    let interfaces: [InterfaceReading], units: DisplayUnits
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Network interfaces").font(.headline)
            ForEach(interfaces) { i in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(i.name + " · " + (i.up ? "Connected" : "Inactive")).font(.headline)
                        Text(i.addresses.joined(separator: " · ")).font(.caption).foregroundStyle(
                            .secondary
                        ).textSelection(.enabled)
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(
                            "↓ " + units.format(i.download, unit: .bytesPerSecond) + "   ↑ "
                                + units.format(i.upload, unit: .bytesPerSecond))
                        Text(
                            "Received " + units.format(i.received, unit: .bytes) + " · Sent "
                                + units.format(i.sent, unit: .bytes)
                        ).font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(12).background(
                    .primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}
struct MemorySummary: View {
    @Bindable var store: PulseStore
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
            ForEach(
                ["memory.used", "memory.available", "memory.compressed", "memory.pressure"],
                id: \.self
            ) { id in
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.metric(id)?.name ?? "Collecting").font(.caption).foregroundStyle(
                        .secondary
                    ).lineLimit(2).frame(height: 32, alignment: .topLeading)
                    Text(store.formatted(id)).font(.title3.weight(.semibold)).monospacedDigit()
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(
                    Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}
struct TopProcesses: View {
    @Bindable var store: PulseStore
    let memory: Bool
    @State private var order: [String] = []
    @State private var rankedInitialCPU = false
    private var verifiedRAM: Double? {
        guard let metric = store.metric("memory.total"), metric.effectiveStatus() == .live else {
            return nil
        }
        return metric.value
    }
    private var rows: [ProcessReading] {
        let index = Dictionary(uniqueKeysWithValues: store.processes.map { ($0.id, $0) })
        return order.compactMap { index[$0] }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(memory ? "Largest memory footprints" : "Highest CPU consumers").font(.headline)
                Spacer()
                Button("Update Ranking") {
                    rank()
                    rankedInitialCPU = true
                }.controlSize(.small)
                Button("All Processes") { store.selection = "Processes" }.controlSize(.small)
            }
            HStack {
                Text("Process")
                Spacer()
                Text(memory ? "Memory" : "CPU").frame(width: 110, alignment: .trailing)
                if memory { Text("Installed RAM").frame(width: 95, alignment: .trailing) }
            }.font(.caption).foregroundStyle(.secondary)
            Divider()
            if rows.isEmpty { Text("Collecting readable processes…").foregroundStyle(.secondary) }
            ForEach(rows) { p in
                HStack(spacing: 12) {
                    Text(p.name).lineLimit(1).truncationMode(.middle).help(p.name)
                    Text(String(p.pid)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    InsightBadge(insight: store.insights[p.id])
                    Spacer()
                    Text(
                        store.units.format(
                            memory ? p.memory : p.cpu, unit: memory ? .bytes : .percent)
                    ).monospacedDigit().frame(width: 110, alignment: .trailing)
                    if memory {
                        Text(
                            p.installedMemoryShare(verifiedRAM).map { String(format: "%.1f%%", $0) }
                                ?? "—"
                        ).monospacedDigit().frame(width: 95, alignment: .trailing)
                    }
                }.font(.callout).padding(.vertical, 4)
            }
            Divider()
            Text(
                memory
                    ? "Share = physical footprint ÷ installed RAM. Resident-size fallbacks have no share estimate. Values refresh; ranking stays fixed until you update it."
                    : "One CPU core = 100%. Values refresh about every two seconds; ranking stays fixed until you update it."
            ).font(.caption).foregroundStyle(.secondary)
        }.padding(18).background(
            Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12)
        ).onAppear {
            rank()
            rankedInitialCPU = memory || store.processes.contains { $0.cpu != nil }
        }.onChange(of: store.processes.contains { $0.cpu != nil }) { _, ready in
            if ready && !rankedInitialCPU {
                rank()
                rankedInitialCPU = true
            }
        }.onChange(of: store.processes.map(\.id)) { _, ids in
            let live = Set(ids)
            order.removeAll { !live.contains($0) }
            if order.count < 8 {
                let known = Set(order)
                let newcomers = store.processes.filter { !known.contains($0.id) }.sorted {
                    memory ? $0.memory > $1.memory : ($0.cpu ?? -1) > ($1.cpu ?? -1)
                }
                order += newcomers.prefix(8 - order.count).map(\.id)
            }
        }
    }
    private func rank() {
        order = Array(
            store.processes.sorted {
                memory ? $0.memory > $1.memory : ($0.cpu ?? -1) > ($1.cpu ?? -1)
            }.prefix(8)
        ).map(\.id)
    }
}

/// A local result message never opens a hidden window or competes with a sheet.
struct OperationMessage: View {
    @Bindable var store: PulseStore
    var body: some View {
        if let message = store.message {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "info.circle").foregroundStyle(.secondary).accessibilityHidden(
                    true)
                Text(message).font(.callout).textSelection(.enabled)
                Spacer(minLength: 8)
                Button {
                    store.message = nil
                } label: {
                    Image(systemName: "xmark")
                }.buttonStyle(.plain).help("Dismiss message").accessibilityLabel("Dismiss message")
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(
                Color.accentColor.opacity(0.045), in: RoundedRectangle(cornerRadius: 8)
            ).padding(.horizontal, 12)
        }
    }
}
