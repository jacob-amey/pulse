import SwiftUI
import PulseCore

/// Native toggle behavior exposes the favorite state and keeps keyboard focus.
struct FavoriteToggle: View {
    @Bindable var store: PulseStore
    let metric: Metric
    var body: some View {
        Toggle(
            isOn: Binding(
                get: { store.favorites.contains(metric.id) },
                set: { value in
                    if value {
                        store.favorites.insert(metric.id)
                    } else {
                        store.favorites.remove(metric.id)
                    }
                })
        ) { Image(systemName: store.favorites.contains(metric.id) ? "star.fill" : "star") }
        .toggleStyle(.button).controlSize(.small)
        .accessibilityLabel("Favorite \(metric.name)")
        .accessibilityValue(store.favorites.contains(metric.id) ? "Favorited" : "Not favorited")
        .help(
            store.favorites.contains(metric.id)
                ? "Remove \(metric.name) from favorites" : "Add \(metric.name) to favorites")
    }
}

struct ChartInspectionLabel: View {
    let date: Date, value: String
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        Text("\(date.formatted(date:.omitted,time:.standard)) · \(value)").font(.caption).padding(5)
            .background(
                reduceTransparency
                    ? AnyShapeStyle(Color(nsColor: .controlBackgroundColor))
                    : AnyShapeStyle(.regularMaterial), in: RoundedRectangle(cornerRadius: 5))
    }
}
