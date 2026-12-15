import SwiftUI
import BunnSDK

private let pal = Palette.make(.day, .clear)
private let produce = ["🥕", "🍎", "🥦", "🍞", "🧀", "🍋", "🥚", "🍌", "🍅", "🥑"]

struct BasketRoot: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var text = ""
    private var m: BasketModel { BasketModel.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            HStack(spacing: 10) {
                BunnyField(placeholder: "Add something…", text: $text, onSubmit: add)
                Button(action: add) { Label("Add", systemImage: "plus") }
                    .buttonStyle(BunnyButtonStyle(prominent: true)).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 24)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    basketCard
                    if !BasketSync.paired { hint }
                    if m.live.isEmpty { empty } else { list }
                    if BasketSync.paired {
                        BunnyToggle(isOn: Binding(get: { m.notify }, set: { m.setNotify($0) }), title: "Tell me when they add or tick things",
                                    subtitle: "One notification per update.")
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
        .task { await m.sync() }
    }

    private func add() { withAnimation(bunnySpring(reduce)) { m.add(text) }; text = "" }

    private var header: some View {
        HStack(spacing: 12) {
            BunnyMascot(BasketModule.logo).frame(width: 34, height: 41)
            VStack(alignment: .leading, spacing: 1) {
                Text("Bunnbasket").font(.serif(26, .semibold))
                if !m.status.isEmpty { Text(m.status).font(.system(size: 12, design: .rounded)).foregroundStyle(pal.inkSoft) }
            }
            Spacer()
        }
        .padding(.horizontal, 24)
    }

    /// The basket fills with a piece of produce for each thing ticked off.
    private var basketCard: some View {
        let total = m.live.count, ticked = m.done.count
        return Card(title: total == 0 ? "Basket" : "\(ticked) of \(total) in the basket", symbol: "basket.fill", palette: pal) {
            HStack(spacing: 4) {
                ForEach(0..<min(total, 10), id: \.self) { i in
                    Text(i < ticked ? produce[i % produce.count] : "·").font(.system(size: 20))
                        .frame(width: 26, height: 26).opacity(i < ticked ? 1 : 0.35)
                        .scaleEffect(i < ticked ? 1 : 0.8)
                }
                Spacer(minLength: 0)
                if ticked > 0 { Button("Clear done") { withAnimation(bunnySpring(reduce)) { m.clearDone() } }.buttonStyle(BunnyButtonStyle()) }
            }
            .animation(bunnySpring(reduce), value: ticked)
        }
    }

    private var hint: some View {
        Card(title: "Share it", symbol: "person.2.fill", palette: pal) {
            Text("Pair in Bunnshare with the one you shop with, and this list is shared with them. Until then it is just yours.")
                .font(.system(size: 13, design: .rounded)).foregroundStyle(pal.inkSoft).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var empty: some View {
        Text("Nothing to get. Add the first thing above.").font(.serif(15)).foregroundStyle(pal.inkSoft).padding(.top, 8)
    }

    private var list: some View {
        VStack(spacing: 8) {
            ForEach(m.todo + m.done) { i in row(i) }
        }
    }

    private func row(_ i: BasketItem) -> some View {
        HStack(spacing: 8) {
            Button { withAnimation(bunnySpring(reduce)) { m.toggle(i.id) } } label: {
                HStack(spacing: 12) {
                    Image(systemName: i.done ? "checkmark.circle.fill" : "circle").font(.system(size: 20))
                        .foregroundStyle(i.done ? Palette.gold : pal.ink.opacity(0.4))
                    Text(i.text).font(.system(size: 15, design: .rounded)).strikethrough(i.done).opacity(i.done ? 0.5 : 1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(scale: 0.98))
            .accessibilityLabel(i.done ? "\(i.text), ticked" : i.text).accessibilityHint("Ticks or unticks")
            Button { withAnimation(bunnySpring(reduce)) { m.remove(i.id) } } label: { Image(systemName: "xmark") }
                .buttonStyle(BunnyIconStyle()).accessibilityLabel("Remove \(i.text)")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            shape.fill(pal.glass); shape.strokeBorder(pal.ink.opacity(0.1), lineWidth: 0.5)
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
