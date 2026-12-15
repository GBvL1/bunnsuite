import SwiftUI
import BunnSDK

private let pal = Palette.make(.day, .clear)
private let produce = ["🥕", "🍎", "🥦", "🍞", "🧀", "🍋", "🥚", "🍌", "🍅", "🥑"]

struct BasketRoot: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var text = ""
    private var m: BasketModel { BasketModel.shared }

    var body: some View {
        BunnyPage(palette: pal) {
            BunnyHeader("Bunnbasket", mascot: BasketModule.logo, subtitle: m.status, palette: pal)
        } content: {
            HStack(spacing: 10) {
                BunnyField(placeholder: "Add something…", text: $text, onSubmit: add)
                Button(action: add) { Label("Add", systemImage: "plus") }
                    .buttonStyle(BunnyButtonStyle(prominent: true)).disabled(blank)
            }
            hero
            if m.live.isEmpty { empty } else { list }
            sharing
        }
        .animation(bunnySpring(reduce), value: m.items)
        .task { await m.sync() }
    }

    private var blank: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
    private func add() { guard !blank else { return }; m.add(text); text = "" }

    /// The basket fills with a piece of produce for each thing ticked off.
    private var hero: some View {
        let total = m.live.count, ticked = m.done.count
        return BunnyHero(palette: pal) {
            BunnyView(breed: .fawn, pose: ticked > 0 && ticked == total ? .leap : .sit, wear: [.basket]).bunnyHop(ticked)
        } text: {
            Text(total == 0 ? "Empty basket" : ticked == total ? "All in the basket!" : "\(ticked) of \(total) in the basket")
                .font(.serif(24, .semibold)).contentTransition(.numericText())
            HStack(spacing: 4) {
                ForEach(0..<min(max(total, 1), 10), id: \.self) { i in
                    Text(i < ticked ? produce[i % produce.count] : "·").font(.system(size: 20))
                        .frame(width: 26, height: 26).opacity(i < ticked ? 1 : 0.35)
                        .scaleEffect(i < ticked ? 1 : 0.8)
                }
            }
            .animation(bunnySpring(reduce), value: ticked)
            if ticked > 0 {
                Button("Clear done") { m.clearDone() }.buttonStyle(BunnyButtonStyle()).padding(.top, 4).transition(.opacity)
            }
        }
    }

    private var empty: some View {
        Text("Nothing to get. Add the first thing above.").font(.serif(15)).foregroundStyle(pal.inkSoft).padding(.vertical, 8)
    }

    private var list: some View {
        VStack(spacing: 8) {
            ForEach(m.todo + m.done) { i in
                row(i).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private func row(_ i: BasketItem) -> some View {
        HStack(spacing: 8) {
            Button { m.toggle(i.id) } label: {
                HStack(spacing: 12) {
                    Image(systemName: i.done ? "checkmark.circle.fill" : "circle").font(.system(size: 20))
                        .foregroundStyle(i.done ? Palette.gold : pal.ink.opacity(0.4))
                        .symbolEffect(.bounce, value: reduce ? false : i.done)
                    Text(i.text).font(.system(size: 15, design: .rounded)).strikethrough(i.done).opacity(i.done ? 0.5 : 1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98))
            .accessibilityLabel(i.done ? "\(i.text), ticked" : i.text).accessibilityHint("Ticks or unticks")
            Button { m.remove(i.id) } label: { Image(systemName: "xmark") }
                .buttonStyle(BunnyIconStyle()).accessibilityLabel("Remove \(i.text)")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .bunnyGlass(pal, radius: 16)
    }

    private var sharing: some View {
        Card(title: "Sharing", symbol: "person.2.fill", palette: pal) {
            if m.paired {
                BunnyToggle(isOn: Binding(get: { m.notify }, set: { m.setNotify($0) }), title: "Tell me when they add or tick things",
                            subtitle: "One notification per update.")
                Button { NSWorkspace.shared.open(URL(string: "bunnsuite://settings/partner")!) } label: { Label("Partner settings", systemImage: "person.2.fill") }
                    .buttonStyle(BunnyButtonStyle())
            } else {
                Text("Choose your partner in Settings and this list is shared with them. Until then it is just yours.")
                    .font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft).fixedSize(horizontal: false, vertical: true)
                Button { NSWorkspace.shared.open(URL(string: "bunnsuite://settings/partner")!) } label: { Label("Set up your partner", systemImage: "person.2.fill") }
                    .buttonStyle(BunnyButtonStyle())
            }
        }
    }
}

/// The row in the suite's menu bar pop-up, only while something is left to get.
struct BasketPeekRow: View {
    var palette: Palette
    var left: Int
    var body: some View {
        Button { NSWorkspace.shared.open(URL(string: "bunnsuite://basket")!) } label: {
            HStack(spacing: 10) {
                Image(systemName: "basket.fill").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Palette.navy).frame(width: 28, height: 28).background(Circle().fill(Palette.gold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bunnbasket").font(.serif(15, .medium))
                    Text("\(left) to get").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft)
                }
                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .accessibilityLabel("\(left) to get. Open Bunnbasket")
    }
}
