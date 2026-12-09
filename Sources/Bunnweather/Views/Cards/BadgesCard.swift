import SwiftUI

/// The badge shelf: earned ones in colour, the rest dimmed with a hint on how to earn them.
struct BadgesCard: View {
    var unlocked: [String: Date]
    var palette: Palette

    var body: some View {
        let have = Achievements.all.filter { unlocked[$0.id] != nil }.count
        Card(title: "Bunny badges · \(have) of \(Achievements.all.count)", symbol: "rosette", palette: palette) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12, alignment: .topLeading)], alignment: .leading, spacing: 12) {
                ForEach(Achievements.all) { b in
                    let on = unlocked[b.id] != nil
                    HStack(spacing: 10) {
                        Image(systemName: b.symbol)
                            .font(.system(size: 15))
                            .frame(width: 36, height: 36)
                            .foregroundStyle(on ? palette.ink : palette.inkSoft.opacity(0.7))
                            .background(Circle().fill(on ? palette.accent.opacity(0.35) : palette.ink.opacity(0.06)))
                            .overlay(Circle().strokeBorder(on ? palette.accent : palette.ink.opacity(0.1), lineWidth: 0.75))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(b.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(on ? palette.ink : palette.inkSoft)
                            Text(on ? "Earned" : b.hint).font(.system(size: 11)).foregroundStyle(palette.inkSoft).lineLimit(2)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(on ? "\(b.title), earned" : "\(b.title), not yet earned. \(b.hint)")
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// "Badge unlocked" pill at the top of the window.
struct BadgeToast: View {
    var text: String
    var palette: Palette
    var body: some View {
        Label(text, systemImage: "rosette")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(palette.ink)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(palette.accent, lineWidth: 1))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
            .padding(.top, 14)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}
