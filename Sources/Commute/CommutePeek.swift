import SwiftUI
@testable import BunnKit

/// One row in the menu bar panel for the pinned stop or trip, styled as a mini "Up next": a small bunny that reflects the
/// moment, the countdown, the ride, and a gold pill when it is time to leave. Only shows inside the commute window, fetches
/// once when the panel opens, and never polls: `CommuteBackground` keeps the widget current.
struct CommutePeekRow: View {
    var palette: Palette
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage(SuiteApp.key) private var app = SuiteApp.weather.rawValue
    @AppStorage(CommuteSettings.pinnedKey) private var pinned = ""
    @Environment(PlacesStore.self) private var places
    @State private var model = CommuteModel.shared

    private func tint(_ delay: Int) -> Color { delay >= 5 ? Color(hex: 0xE87A72) : delay >= 1 ? Color(hex: 0xE8C468) : Color(hex: 0x8FD3A8) }

    var body: some View {
        if !pinned.isEmpty, CommuteSettings.inWindow(), let section = model.sections(limit: 3).first {
            let walk = CommuteSettings.walkMin
            let m = TravelFeed.Moment(section: section, walkMin: walk)
            let loading = m.row == nil && model.fetching
            Button {
                app = "commute"
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
                NSWorkspace.shared.open(URL(string: "bunnsuite://commute")!)
            } label: {
                HStack(spacing: 10) {
                    BunnyView(pose: m.pose == .sleep ? .sleep : m.pose == .leap ? .leap : .sit,
                              wear: Outfit.walk((places.here ?? places.selected).flatMap { places.weather[$0.id] }.map { Outfit.of($0.forecast, tz: $0.timezone) }),
                              earTwitch: loading ? 1 : 0, earDroop: m.bad ? 1 : 0)
                        .frame(width: 34, height: 41)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(section.title).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft).lineLimit(1)
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(loading ? "Loading…" : m.text).font(.serif(m.row == nil ? 16 : 24, .light))
                                .foregroundStyle(m.row.map { tint($0.delay) } ?? palette.inkSoft)
                                .contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.7)
                            if let r = m.row {
                                HStack(spacing: 3) {
                                    Image(systemName: r.symbol).font(.system(size: 9, weight: .semibold))
                                    if !r.badge.isEmpty { Text(r.badge).font(.system(size: 11, weight: .semibold, design: .rounded)).lineLimit(1) }
                                }
                                .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(palette.ink.opacity(0.12)))
                                if r.delay > 0 {
                                    Text("+\(r.delay)").font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit()).foregroundStyle(tint(r.delay))
                                }
                            }
                        }
                        if m.go {
                            Label("Leave now", systemImage: "figure.walk").font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(Palette.navy).padding(.horizontal, 8).padding(.vertical, 2).background(Capsule().fill(Palette.gold))
                        } else if let c = m.cancelled {
                            Label("\(c.badge) cancelled", systemImage: "xmark.circle.fill").font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundStyle(Color(hex: 0xE87A72))
                        } else if let r = m.row {
                            Text(r.end.map { "→ \($0.formatted(date: .omitted, time: .shortened))" } ?? r.title)
                                .font(.system(size: 11, design: .rounded)).foregroundStyle(palette.inkSoft).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(palette.inkSoft)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(palette.glass, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(PressStyle(scale: 0.98))
            .accessibilityLabel("\(section.title): \(m.text)" + (m.go ? ", time to leave" : ""))
        }
    }

    /// Called from the panel's `onAppear`: fetches the pinned item once.
    static func opened() { Task { @MainActor in
        guard CommuteModel.shared.pinned != nil, CommuteSettings.inWindow() else { return }
        await CommuteModel.shared.refreshPinned()
    } }
}

/// A tram mark for the menu bar label when the pinned trip is cancelled or badly late, like the unread dot.
enum CommuteMark {
    @MainActor static var needsAttention: Bool {
        guard CommuteSettings.inWindow(), let r = CommuteModel.shared.sections(limit: 1).first?.rows.first else { return false }
        return r.cancelled || r.delay >= 5
    }
}
