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
    private var breed: Breed { Breed(rawValue: breedRaw) ?? .lop }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    preview
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 14, alignment: .top)], spacing: 14) {
                        Card(title: "Who", symbol: "hare.fill", palette: pal) { breeds }
                        Card(title: "How it lives", symbol: "pawprint.fill", palette: pal) { behaviour }
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 24)
            }
        }
        .padding(.top, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [pal.top, pal.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(pal.ink)
        .environment(\.colorScheme, pal.isLight ? .light : .dark)
        // Local settings never reach dataChanged, so the controller is told here.
        .onChange(of: on) { PetController.shared.refresh() }
        .onChange(of: breedRaw) { PetController.shared.refresh() }
        .onChange(of: size) { PetController.shared.refresh() }
        .onChange(of: weather) { PetController.shared.refresh() }
        .onChange(of: nap) { PetController.shared.refresh() }
        .onChange(of: display) { PetController.shared.refresh() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            BunnyMascot(PetModule.logo).frame(width: 34, height: 41)
            Text("Bunnpet").font(.serif(26, .semibold))
            Spacer()
            Button { withAnimation(bunnySpring(reduce)) { on.toggle() } } label: {
                Label(on ? "Put it away" : "Let it out", systemImage: on ? "house.fill" : "pawprint.fill").contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(BunnyButtonStyle(prominent: true))
        }
        .padding(.horizontal, 24)
    }

    private var preview: some View {
        HStack(spacing: 22) {
            BunnyView(breed: breed, pose: on ? .sit : .sleep, wear: on ? [.scarf] : [.nightcap]).frame(width: 100, height: 120)
                .animation(bunnySpring(reduce), value: on)
            VStack(alignment: .leading, spacing: 6) {
                Text(on ? PetStatus.shared.text : "Asleep in the Bunnsuite").font(.serif(22, .medium))
                Text(on ? "Click it for a pat. It naps when you do and wakes when you come back." : "Let it out and it will hop around your desktop: along the Dock, and up onto the tops of your windows.")
                    .font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .background {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            shape.fill(.ultraThinMaterial.opacity(0.35)); shape.fill(pal.glass); shape.strokeBorder(pal.ink.opacity(0.1), lineWidth: 0.5)
        }
    }

    private var breeds: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 8)], spacing: 8) {
                ForEach(Breed.allCases, id: \.rawValue) { b in
                    Button { withAnimation(bunnySpring(reduce)) { breedRaw = b.rawValue } } label: {
                        BunnyView(breed: b, pose: .sit).frame(width: 40, height: 48)
                            .frame(width: 56, height: 64)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(breedRaw == b.rawValue ? Palette.gold.opacity(0.85) : pal.ink.opacity(0.08)))
                    }
                    .buttonStyle(PressStyle(scale: 0.94))
                    .accessibilityLabel("\(String(describing: b)) bunny").accessibilityAddTraits(breedRaw == b.rawValue ? .isSelected : [])
                }
            }
            Text("Size").font(.serif(13)).foregroundStyle(pal.inkSoft)
            BunnyChips(options: PetData.sizeLabels.enumerated().map { (id: $0.offset, label: $0.element) }, selection: $size)
        }
    }

    private var behaviour: some View {
        VStack(alignment: .leading, spacing: 12) {
            BunnyToggle(isOn: $weather, title: "Dress for the weather", subtitle: "Wears what Bunnweather would put on for a walk.")
            BunnyToggle(isOn: $nap, title: "Nap when I'm away", subtitle: "Curls up after 4 minutes without keyboard or mouse.")
            if NSScreen.screens.count > 1 {
                Menu {
                    ForEach(NSScreen.screens, id: \.self) { s in
                        let id = (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue ?? 0
                        Button(s.localizedName) { display = id }
                    }
                } label: { Label("Lives on: " + (NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.intValue == display })?.localizedName ?? "main display"), systemImage: "display") }
                    .menuStyle(.button).buttonStyle(BunnyButtonStyle()).fixedSize()
            }
            Button { PetController.shared.giveCarrot() } label: { Label("Give a carrot", systemImage: "carrot.fill") }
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
