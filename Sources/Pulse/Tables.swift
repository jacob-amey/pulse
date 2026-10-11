import SwiftUI
import PulseCore

private struct SensorRow: Identifiable {
    let metric: Metric, display: String
    var id: String { metric.id }
    var name: String { metric.name }
    var category: String { metric.category.rawValue }
    var source: String { metric.source }
    var value: Double { metric.value ?? -.infinity }
    var status: String { metric.effectiveStatus().rawValue }
}
struct SensorsView: View {
    @Bindable var store: PulseStore
    let category: PulseCore.Category?, onDetail: (Metric) -> Void
    @State private var search = ""
    @State private var group = "All categories"
    @State private var favoritesOnly = false
    @State private var selection: Set<String> = []
    @State private var sort = [
        KeyPathComparator(\SensorRow.category), KeyPathComparator(\SensorRow.name),
    ]
    private var rows: [SensorRow] {
        store.availableMetrics.filter { m in
            (category == nil || m.category == category)
                && (group == "All categories" || m.category.rawValue == group)
                && (!favoritesOnly || store.favorites.contains(m.id))
                && (search.isEmpty
                    || (m.name + " " + m.rawID + " " + m.source + " " + m.id)
                        .localizedCaseInsensitiveContains(search))
        }.map { SensorRow(metric: $0, display: store.units.format(metric: $0)) }.sorted(using: sort)
    }
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                TextField("Search sensors, sources, or identifiers", text: $search).textFieldStyle(
                    .roundedBorder)
                Picker("Group", selection: $group) {
                    Text("All categories").tag("All categories")
                    ForEach(PulseCore.Category.allCases) { c in Text(c.rawValue).tag(c.rawValue) }
                }.frame(width: 180)
                Toggle("Favorites", isOn: $favoritesOnly).toggleStyle(.button)
            }
            Table(rows, selection: $selection, sortOrder: $sort) {
                TableColumn("Favorite") { row in FavoriteToggle(store: store, metric: row.metric) }
                    .width(55)
                TableColumn("Sensor", value: \.name) { row in Text(row.name).lineLimit(1) }.width(
                    min: 150, ideal: 230)
                TableColumn("Category", value: \.category).width(120)
                TableColumn("Reading", value: \.value) { row in Text(row.display).monospacedDigit()
                }.width(130)
                TableColumn("State", value: \.status) { row in
                    StatusView(status: store.paused ? .stale : row.metric.effectiveStatus())
                }.width(135)
                TableColumn("Source", value: \.source) { row in
                    Text(row.source).font(.caption).foregroundStyle(.secondary)
                }.width(min: 100, ideal: 160)
            }.contextMenu(forSelectionType: String.self) { ids in
                if let id = ids.first, let m = store.metric(id) {
                    Button("Inspect Sensor") { onDetail(m) }
                    Button(store.isOverviewVisible(id) ? "Hide on Overview" : "Show on Overview") {
                        store.togglePin(id)
                    }
                    Button(
                        store.configuration.menuItems.contains(id)
                            ? "Unpin from Menu Bar" : "Pin to Menu Bar"
                    ) { store.toggleMenuPin(id) }
                }
            } primaryAction: { ids in
                if let id = ids.first, let m = store.metric(id) { onDetail(m) }
            }
            HStack {
                Text("\(rows.count) sensors · grouped by category · click a column to sort").font(
                    .caption
                ).foregroundStyle(.secondary)
                Spacer()
                Button("Inspect Selected") {
                    if let id = selection.first, let m = store.metric(id) { onDetail(m) }
                }.disabled(selection.count != 1)
                Menu("Export Selected") {
                    Button("CSV…") { export(false) }
                    Button("JSON…") { export(true) }
                }.disabled(selection.isEmpty)
            }
        }.padding(20)
    }
    private func export(_ json: Bool) {
        store.saveExport(metrics: store.metrics.filter { selection.contains($0.id) }, json: json)
    }
}
private struct ProcessRow: Identifiable {
    let process: ProcessReading
    var id: String { process.id }
    var name: String { process.name }
    var pid: Int32 { process.pid }
    var cpu: Double { process.cpu ?? -1 }
    var memory: Double { process.memory }
    var threads: Int { process.threads }
}
struct ProcessesView: View {
    @Bindable var store: PulseStore
    @State private var search = ""
    @State private var sort = [KeyPathComparator(\ProcessRow.cpu, order: .reverse)]
    @State private var order: [String] = []
    @State private var rankedInitialCPU = false
    @State private var selection: Set<String> = []
    private var rows: [ProcessRow] {
        let index = Dictionary(
            uniqueKeysWithValues: store.processes.map { ($0.id, ProcessRow(process: $0)) })
        return order.compactMap { index[$0] }.filter {
            search.isEmpty || $0.name.localizedCaseInsensitiveContains(search)
                || String($0.pid).contains(search)
        }
    }
    var body: some View {
        VStack(spacing: 14) {
            HStack {
                TextField("Search by process name or PID", text: $search).textFieldStyle(
                    .roundedBorder)
                Button("Update Ranking") {
                    rank()
                    rankedInitialCPU = true
                }
                Spacer()
                Text("\(store.processes.count) readable processes").font(.caption).foregroundStyle(
                    .secondary)
            }
            Table(rows, selection: $selection, sortOrder: $sort) {
                TableColumn("Process", value: \.name) { p in
                    HStack {
                        Text(p.name).lineLimit(1).truncationMode(.middle).help(p.name)
                        InsightBadge(insight: store.insights[p.id])
                    }
                }.width(min: 160, ideal: 280)
                TableColumn("PID", value: \.pid) { p in
                    Text(String(p.pid)).monospacedDigit().frame(
                        maxWidth: .infinity, alignment: .trailing)
                }.width(70)
                TableColumn("CPU", value: \.cpu) { p in
                    Text(store.units.format(p.process.cpu, unit: .percent)).monospacedDigit().frame(
                        maxWidth: .infinity, alignment: .trailing)
                }.width(110)
                TableColumn("Memory", value: \.memory) { p in
                    Text(store.units.format(p.memory, unit: .bytes)).monospacedDigit().frame(
                        maxWidth: .infinity, alignment: .trailing)
                }.width(130)
                TableColumn("Memory measure") { p in
                    Text(p.process.footprint ? "Physical footprint" : "Resident size").font(
                        .caption
                    ).foregroundStyle(.secondary)
                }.width(135)
                TableColumn("Threads", value: \.threads) { p in
                    Text(String(p.threads)).monospacedDigit().frame(
                        maxWidth: .infinity, alignment: .trailing)
                }.width(65)
            }
            if store.processes.isEmpty {
                Text("Collecting readable processes…").font(.callout).foregroundStyle(.secondary)
            }
            Text(
                "Live values update in place. Click a column or Update Ranking to reorder. CPU uses one core as 100% and can exceed 100%. Memory is physical footprint, with resident fallback identified. macOS may withhold some processes."
            ).font(.caption).foregroundStyle(.secondary)
        }.padding(20).onAppear {
            rank()
            rankedInitialCPU = store.processes.contains { $0.cpu != nil }
        }.onChange(of: sort) { _, _ in
            rank()
            rankedInitialCPU = true
        }.onChange(of: store.processes.contains { $0.cpu != nil }) { _, ready in
            if ready && !rankedInitialCPU {
                rank()
                rankedInitialCPU = true
            }
        }.onChange(of: store.processes.map(\.id)) { _, ids in
            let live = Set(ids)
            order.removeAll { !live.contains($0) }
            let known = Set(order)
            order += store.processes.filter { !known.contains($0.id) }.map {
                ProcessRow(process: $0)
            }.sorted(using: sort).map(\.id)
        }
    }
    private func rank() {
        order = store.processes.map { ProcessRow(process: $0) }.sorted(using: sort).map(\.id)
    }
}
struct InsightBadge: View {
    let insight: ProcessInsight?
    @State private var showing = false
    var body: some View {
        if let insight {
            Button {
                showing.toggle()
            } label: {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.secondary)
            }.buttonStyle(.plain).help(insight.explanation).accessibilityLabel(insight.title)
                .accessibilityValue(insight.explanation).popover(isPresented: $showing) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(insight.title).font(.headline)
                        Text(insight.explanation).font(.callout)
                    }.padding(16).frame(width: 320)
                }
        }
    }
}
struct SensorDetail: View {
    @Bindable var store: PulseStore
    let id: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Sensor Details").font(.title2.weight(.semibold))
                Spacer()
                HistoryWindowPicker(store: store)
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            OperationMessage(store: store)
            if let metric = store.metric(id) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HistoryPanel(store: store, metric: metric)
                        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                            row("Identifier", metric.id)
                            row("Category", metric.category.rawValue)
                            row("Source", metric.source)
                            row("Value type", metric.derived ? "Derived" : "Directly reported")
                            row("Hardware", metric.applicability)
                            row("Permissions", metric.permission)
                            row(
                                "Raw key / type",
                                metric.rawID.isEmpty ? "Not applicable" : metric.rawID)
                            row(
                                "Last sample",
                                metric.sampledAt?.formatted(date: .abbreviated, time: .standard)
                                    ?? "No valid sample")
                            row("Freshness limit", String(format: "%.0f seconds", metric.freshness))
                        }
                        if !metric.meaning.isEmpty {
                            Text("Meaning").font(.headline)
                            Text(metric.meaning).font(.callout).textSelection(.enabled)
                        }
                        if !metric.limitation.isEmpty {
                            Text("Limitations").font(.headline)
                            Text(metric.limitation).font(.callout).foregroundStyle(.secondary)
                        }
                        HStack {
                            Button("Export CSV…") {
                                store.saveExport(metrics: [metric], json: false)
                            }
                            Button("Export JSON…") {
                                store.saveExport(metrics: [metric], json: true)
                            }
                        }
                    }
                }
            }
        }.padding(24).frame(width: 760, height: 700).onExitCommand { dismiss() }
    }
    private func row(_ title: String, _ text: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(text).textSelection(.enabled)
        }.font(.caption)
    }
}
