import SwiftUI
import PulseCore

struct CustomizationView: View {
    @Bindable var store: PulseStore
    @Environment(\.dismiss) private var dismiss
    @State private var choosingMenu = false
    private var blockIDs: [String] {
        store.configuration.order.filter { store.supportedIDs.contains($0) }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Customize Pulse").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }.padding(20)
            Form {
                Section("Overview blocks") {
                    Text("Move blocks with the arrows. Hidden blocks can be restored here.").font(
                        .caption
                    ).foregroundStyle(.secondary)
                    ForEach(blockIDs, id: \.self) { id in
                        HStack {
                            Toggle(
                                OverviewCardSpec.title(id, store: store),
                                isOn: Binding(
                                    get: { !store.configuration.hidden.contains(id) },
                                    set: {
                                        if $0 {
                                            store.configuration.hidden.remove(id)
                                        } else {
                                            store.hideBlock(id)
                                        }
                                    }))
                            Spacer()
                            Button {
                                store.configuration.move(id, by: -1, among: store.supportedIDs)
                            } label: {
                                Image(systemName: "arrow.up")
                            }.help("Move up").accessibilityLabel(
                                "Move \(OverviewCardSpec.title(id,store:store)) earlier"
                            ).disabled(blockIDs.first == id)
                            Button {
                                store.configuration.move(id, by: 1, among: store.supportedIDs)
                            } label: {
                                Image(systemName: "arrow.down")
                            }.help("Move down").accessibilityLabel(
                                "Move \(OverviewCardSpec.title(id,store:store)) later"
                            ).disabled(blockIDs.last == id)
                        }.controlSize(.small)
                    }
                    Button("Restore Default Arrangement") { store.restoreLayout() }
                }
                Section("Menu bar") {
                    Text(
                        "Up to six verified readings. Every item uses a fixed width as its value changes."
                    ).font(.caption).foregroundStyle(.secondary)
                    ForEach(store.configuration.menuItems, id: \.self) { id in
                        HStack {
                            Label(
                                store.metric(id)?.name ?? "Unavailable saved reading",
                                systemImage: store.metric(id)?.category.symbol
                                    ?? "questionmark.circle")
                            if !store.supportedIDs.contains(id) {
                                Text("Unavailable").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                moveMenu(id, -1)
                            } label: {
                                Image(systemName: "arrow.up")
                            }.disabled(store.configuration.menuItems.first == id).help(
                                "Move menu reading left"
                            ).accessibilityLabel(
                                "Move \(store.metric(id)?.name ?? "saved reading") left in menu bar"
                            )
                            Button {
                                moveMenu(id, 1)
                            } label: {
                                Image(systemName: "arrow.down")
                            }.disabled(store.configuration.menuItems.last == id).help(
                                "Move menu reading right"
                            ).accessibilityLabel(
                                "Move \(store.metric(id)?.name ?? "saved reading") right in menu bar"
                            )
                            Button {
                                store.toggleMenuPin(id)
                            } label: {
                                Image(systemName: "minus.circle")
                            }.help("Remove menu reading").accessibilityLabel(
                                "Remove \(store.metric(id)?.name ?? "saved reading") from menu bar")
                        }.controlSize(.small)
                    }
                    Button("Add Menu Bar Reading…") { choosingMenu = true }.disabled(
                        store.configuration.menuItems.count >= 6)
                    Button("Restore Default Menu Bar") {
                        store.configuration.menuItems = ["cpu.utilization"]
                    }
                }
            }.formStyle(.grouped)
        }.frame(width: 600, height: 700).onExitCommand { dismiss() }.sheet(
            isPresented: $choosingMenu
        ) { MenuReadingPicker(store: store) }
    }
    private func moveMenu(_ id: String, _ delta: Int) {
        guard let i = store.configuration.menuItems.firstIndex(of: id) else { return }
        let target = i + delta
        guard store.configuration.menuItems.indices.contains(target) else { return }
        store.configuration.menuItems.swapAt(i, target)
    }
}

struct MenuReadingPicker: View {
    @Bindable var store: PulseStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Add a Menu Bar Reading").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            TextField("Search verified readings", text: $search).textFieldStyle(.roundedBorder)
            List(
                store.availableMetrics.filter {
                    $0.unit != .count
                        && (search.isEmpty
                            || ($0.name + " " + $0.category.rawValue)
                                .localizedCaseInsensitiveContains(search))
                }
            ) { metric in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(metric.name)
                        Text(metric.category.rawValue).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(store.formatted(metric.id)).monospacedDigit().foregroundStyle(.secondary)
                    Button(store.configuration.menuItems.contains(metric.id) ? "Unpin" : "Pin") {
                        store.toggleMenuPin(metric.id)
                    }.accessibilityLabel(
                        "\(store.configuration.menuItems.contains(metric.id) ? "Unpin":"Pin") \(metric.name) \(store.configuration.menuItems.contains(metric.id) ? "from":"to") menu bar"
                    ).disabled(
                        !store.configuration.menuItems.contains(metric.id)
                            && store.configuration.menuItems.count >= 6)
                }
            }.listStyle(.inset)
        }.padding(20).frame(width: 590, height: 560).onExitCommand { dismiss() }
    }
}
