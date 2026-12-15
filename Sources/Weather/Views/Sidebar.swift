import SwiftUI
import BunnSDK

/// Trip forecast, behind one icon in the weather sidebar.
struct TripPanel: View {
    var palette: Palette

    var body: some View {
        ScrollView {
            TripCard(palette: palette).padding(12)
        }
        .scrollIndicators(.never)
        .frame(width: 420, height: 560)
        .background(LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom))
    }
}

struct Sidebar: View {
    @Environment(PlacesStore.self) private var store
    var palette: Palette
    @State private var query = ""
    @State private var results: [Place] = []
    @State private var searched = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Drag-to-reorder: the lifted card follows the pointer, the others slide out of its way.
    @State private var dragID: String?
    @State private var dragY: CGFloat = 0
    @State private var rowStep: CGFloat = 101   // card height + spacing, measured below
    @State private var justDropped = false      // the mouse-up that ends a drag must not also select the card

    @State private var showTrip = false
    @State private var showCompare = false
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                BunnyMascot(WeatherModule.logo).frame(width: 30, height: 36)
                Text("Bunnweather").font(.serif(16, .semibold)).foregroundStyle(palette.ink).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Button { showCompare.toggle() } label: { Image(systemName: "rectangle.split.2x1").font(.system(size: 13, weight: .medium)) }
                .buttonStyle(BunnyIconStyle(size: 30)).help("Compare two places").accessibilityLabel("Compare two places")
                .popover(isPresented: $showCompare, arrowEdge: .bottom) { ComparePanel(palette: palette).environment(\.bunnyInk, palette.ink) }
                Button { showTrip.toggle() } label: { Image(systemName: "suitcase").font(.system(size: 13, weight: .medium)) }
                .buttonStyle(BunnyIconStyle(size: 30)).help("Trip forecast").accessibilityLabel("Trip forecast")
                .popover(isPresented: $showTrip, arrowEdge: .bottom) { TripPanel(palette: palette).environment(\.bunnyInk, palette.ink) }
            }
            .padding(.top, 38)

            // The suite's field look: soft glass capsule with a gold ring while typing.
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(palette.inkSoft).padding(.leading, 4)
                TextField("Search a city", text: $query).textFieldStyle(.plain).foregroundStyle(palette.ink)
                    .font(.system(size: 13, weight: .medium, design: .rounded)).focused($searching)
                    .onSubmit { if let first = results.first { choose(first) } }
                Button { store.useMyLocation() } label: { Image(systemName: "location") }
                    .buttonStyle(BunnyIconStyle(size: 26))
                    .help("Use my location").accessibilityLabel("Use my location")
            }
            .padding(.leading, 8).padding(.trailing, 3).padding(.vertical, 3)
            .background(Capsule().fill(palette.ink.opacity(searching ? 0.14 : 0.09)))
            .overlay(Capsule().strokeBorder(Palette.gold.opacity(searching ? 0.9 : 0), lineWidth: 1.5))
            .animation(.easeOut(duration: 0.15), value: searching)

            if let message = store.locationMessage {
                Text(message).font(.caption).foregroundStyle(palette.inkSoft)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            ScrollView {
                VStack(spacing: 8) {
                    if query.count >= 2 {
                        ForEach(results) { p in
                            Button { choose(p) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(.serif(14, .medium))
                                    Text(p.region).font(.caption).foregroundStyle(palette.inkSoft)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle(scale: 0.98)).foregroundStyle(palette.ink)
                        }
                        if results.isEmpty && searched {
                            Text("No place by that name.").font(.caption).foregroundStyle(palette.inkSoft)
                        }
                    } else {
                        ForEach(Array(store.places.enumerated()), id: \.element.id) { i, p in
                            let lifted = dragID == p.id
                            PlaceRow(place: p, lifted: lifted, selectable: dragID == nil && !justDropped)
                                .background { GeometryReader { g in Color.clear.onAppear { rowStep = g.size.height + 8 } } }
                                .scaleEffect(lifted && !reduceMotion ? 1.035 : 1)
                                .shadow(color: .black.opacity(lifted ? 0.3 : 0), radius: lifted ? 18 : 0, y: lifted ? 10 : 0)
                                .offset(y: lifted ? dragY : shift(i))
                                .zIndex(lifted ? 1 : 0)
                                .animation(lifted ? .interactiveSpring(duration: 0.18) : spring, value: dragY)
                                .simultaneousGesture(reorder(p, at: i))
                                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity),
                                                        removal: .scale(scale: 0.9).combined(with: .opacity)))
                        }
                    }
                }
            }
            .scrollIndicators(.never)
            .animation(spring, value: store.places.map(\.id))
        }
        .padding(.horizontal, 12)
        .frame(width: 252)
        .background(Color.black.opacity(palette.isLight ? 0.04 : 0.18))
        .task(id: query) {
            searched = false
            guard query.count >= 2 else { results = []; return }
            try? await Task.sleep(for: .milliseconds(300))  // debounce
            if Task.isCancelled { return }
            let found = await PlacesStore.search(query)
            if Task.isCancelled { return }
            results = found
            searched = true
        }
    }

    private var spring: Animation? { reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.2) }

    /// Where the lifted card would land if dropped now.
    private var target: Int? {
        guard let id = dragID, let from = store.places.firstIndex(where: { $0.id == id }) else { return nil }
        return min(max(from + Int((dragY / rowStep).rounded()), 0), store.places.count - 1)
    }

    /// Cards between the lifted card's old and new slot step aside by one row.
    private func shift(_ i: Int) -> CGFloat {
        guard let id = dragID, let from = store.places.firstIndex(where: { $0.id == id }), let to = target else { return 0 }
        if from < to, i > from, i <= to { return -rowStep }
        if to < from, i >= to, i < from { return rowStep }
        return 0
    }

    private func reorder(_ p: Place, at i: Int) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { v in
                if dragID == nil { justDropped = true; withAnimation(spring) { dragID = p.id } }
                let before = target
                dragY = v.translation.height
                if target != before { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            }
            .onEnded { _ in
                let to = target ?? i
                // Move and reset together, so the card springs from where it is into its new slot.
                withAnimation(spring) {
                    store.move(p.id, to: to)
                    dragID = nil
                    dragY = 0
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { justDropped = false }
            }
    }

    private func choose(_ p: Place) {
        store.add(p)
        query = ""
    }
}

/// Each place wears its own sky, like the Apple list.
private struct PlaceRow: View {
    @Environment(PlacesStore.self) private var store
    var place: Place
    var lifted = false
    var selectable = true

    var body: some View {
        let r = store.weather[place.id]
        let mood = Mood.of(r)
        let p = mood.palette
        let selected = store.selectedID == place.id
        Button { if selectable { withAnimation(.snappy(duration: 0.3)) { store.selectedID = place.id } } } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            if place.isCurrent == true { Image(systemName: "location.fill").font(.system(size: 10)).accessibilityHidden(true) }
                            Text(place.name).font(.serif(16, .semibold)).lineLimit(1)
                        }
                        Text(place.isCurrent == true ? "My Location" : r.map { clock(Date(), $0.timezone) } ?? place.region).font(.caption).foregroundStyle(p.inkSoft).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(r.map { deg($0.forecast.current.temp.mean) } ?? "–").font(.serif(30, .light))
                }
                HStack {
                    Text(r?.forecast.current.condition.label ?? (store.failed.contains(place.id) ? "Unavailable" : "Loading…"))
                    Spacer()
                    if let today = r?.forecast.daily.first { Text("H:\(deg(today.high.mean))  L:\(deg(today.low.mean))") }
                }
                .font(.caption)
            }
            .foregroundStyle(p.ink)
            .padding(12)
            .overlay(alignment: .bottom) {
                // The place's own bunny, peeking up from the edge of its card.
                // Picked up, it pops its head out further and stretches, ears perked.
                BunnyView(breed: .of(place.id), stretch: lifted ? 0.6 : 0)
                    .frame(width: 40, height: 48)
                    .offset(x: 14, y: lifted ? 4 : 13)
                    .animation(.spring(duration: 0.3, bounce: 0.5), value: lifted)
            }
            .background(LinearGradient(colors: [p.top, p.bottom], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Palette.gold : p.ink.opacity(0.12), lineWidth: selected ? 1.5 : 0.5))
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .contextMenu {
            let i = store.places.firstIndex(of: place) ?? 0
            Button("Move Up") { store.move(place.id, to: i - 1) }.disabled(i == 0)
            Button("Move Down") { store.move(place.id, to: i + 1) }.disabled(i == store.places.count - 1)
            Button("Remove \(place.name)", role: .destructive) { store.remove(place) }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
