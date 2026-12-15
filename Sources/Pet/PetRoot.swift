import SwiftUI
import BunnSDK

private let pal = Palette.make(.day, .clear)

struct PetRoot: View {
    @AppStorage(PetData.Key.on, store: PetData.store) private var on = false
    @AppStorage(PetData.Key.breed, store: PetData.store) private var breedRaw = Breed.lop.rawValue
    @AppStorage(PetData.Key.size, store: PetData.store) private var size = 1
    @AppStorage(PetData.Key.weather, store: PetData.store) private var weather = true
    @AppStorage(PetData.Key.nap, store: PetData.store) private var nap = true
    @AppStorage(PetData.Key.display, store: PetData.store) private var display = 0
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var carrots = 0
    private var breed: Breed { Breed(rawValue: breedRaw) ?? .lop }

    var body: some View {
        BunnyPage(palette: pal) {
            BunnyHeader("Bunnpet", mascot: PetModule.logo, palette: pal) {
                Button { withAnimation(bunnySpring(reduce)) { on.toggle() } } label: {
                    Label(on ? "Put it away" : "Let it out", systemImage: on ? "house.fill" : "pawprint.fill").contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(BunnyButtonStyle(prominent: true))
            }
        } content: {
            hero
            BunnyPair {
                Card(title: "Who", symbol: "hare.fill", palette: pal) { breeds }
            } _: {
                Card(title: "How it lives", symbol: "pawprint.fill", palette: pal) { behaviour }
            }
        }
        // Local settings never reach dataChanged, so the controller is told here.
        .onChange(of: on) { PetController.shared.refresh() }
        .onChange(of: breedRaw) { PetController.shared.refresh() }
        .onChange(of: size) { PetController.shared.refresh() }
        .onChange(of: weather) { PetController.shared.refresh() }
        .onChange(of: nap) { PetController.shared.refresh() }
        .onChange(of: display) { PetController.shared.refresh() }
    }

    /// The real look, at the chosen breed and size; it hops when it is let out and when it gets a carrot.
    private var hero: some View {
        BunnyHero(palette: pal) {
            BunnyView(breed: breed, pose: on ? .sit : .sleep, wear: on ? [] : [.nightcap])
                .scaleEffect([0.85, 1, 1.12][size], anchor: .bottom)
                .bunnyHop(carrots * 2 + (on ? 1 : 0))
                .animation(bunnySpring(reduce), value: size)
        } text: {
            Text(on ? "Out and about" : "Asleep in the Bunnsuite").font(.serif(24, .semibold)).contentTransition(.opacity)
            if on { Text(PetStatus.shared.text).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(pal.inkSoft).contentTransition(.opacity) }
            Text(on ? "Click it for a pat. It naps when you do and wakes when you come back." : "Let it out and it will hop around your desktop: along the Dock, and up onto the tops of your windows.")
                .font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft).fixedSize(horizontal: false, vertical: true)
        }
        .animation(bunnySpring(reduce), value: on)
    }

    private var breeds: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 8)], spacing: 8) {
                ForEach(Breed.allCases, id: \.rawValue) { b in
                    let picked = breedRaw == b.rawValue
                    Button { withAnimation(bunnySpring(reduce)) { breedRaw = b.rawValue } } label: {
                        BunnyView(breed: b, pose: .sit).frame(width: 40, height: 48)
                            .frame(width: 56, height: 64)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(picked ? Palette.gold.opacity(0.85) : pal.ink.opacity(0.08)))
                            .scaleEffect(picked ? 1.06 : 1)
                    }
                    .buttonStyle(PressStyle(scale: 0.94))
                    .accessibilityLabel("\(String(describing: b)) bunny").accessibilityAddTraits(picked ? .isSelected : [])
                }
            }
            Text("Size").font(.serif(13)).foregroundStyle(pal.inkSoft)
            BunnyChips(options: PetData.sizeLabels.enumerated().map { (id: $0.offset, label: $0.element) }, selection: $size)
        }
    }

    private var screens: [(id: Int, label: String)] {
        [(0, "Main display")] + NSScreen.screens.compactMap { s in
            (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { ($0.intValue, s.localizedName) }
        }
    }

    private var behaviour: some View {
        VStack(alignment: .leading, spacing: 12) {
            BunnyToggle(isOn: $weather, title: "Dress for the weather", subtitle: "Wears what Bunnweather would put on for a walk.")
            BunnyToggle(isOn: $nap, title: "Nap when I'm away", subtitle: "Curls up after 4 minutes without keyboard or mouse.")
            if NSScreen.screens.count > 1 {
                HStack { Text("Lives on").font(.serif(13)).foregroundStyle(pal.inkSoft); Spacer(); BunnyMenu(options: screens, selection: $display) }
            }
            Button { carrots += 1; PetController.shared.giveCarrot() } label: { Label("Give a carrot", systemImage: "carrot.fill") }
                .buttonStyle(BunnyButtonStyle()).disabled(!on)
        }
    }
}

/// The row in the suite's menu bar pop-up: where the bunny is, and a switch.
struct PetPeekRow: View {
    var palette: Palette
    @AppStorage(PetData.Key.on, store: PetData.store) private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        HStack(spacing: 10) {
            Button { NSWorkspace.shared.open(URL(string: "bunnsuite://pet")!) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "pawprint.fill").font(.system(size: 13, weight: .bold))
                        .foregroundStyle(on ? Palette.navy : palette.ink.opacity(0.7))
                        .frame(width: 28, height: 28).background(Circle().fill(on ? Palette.gold : palette.ink.opacity(0.11)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Bunnpet").font(.serif(15, .medium))
                        Text(on ? PetStatus.shared.text : "Asleep in the Bunnsuite").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98))
            .accessibilityLabel("Open Bunnpet")
            BunnyToggle(isOn: $on).accessibilityLabel("Bunnpet")
        }
        .animation(bunnySpring(reduce), value: on)
        .onChange(of: on) { PetController.shared.refresh() }
    }
}
