import SwiftUI
import BunnSDK

/// "Best time today" for a walk, a run or laundry, from the hours still ahead.
struct BestTimeCard: View {
    var f: Forecast
    var tz: TimeZone
    var palette: Palette
    @AppStorage("bestActivity", store: WeatherData.store) private var activity = Activity.walk.rawValue

    var body: some View {
        let a = Activity(rawValue: activity) ?? .walk
        let slot = BestTime.of(f, tz: tz, activity: a)
        Card(title: "Best time today", symbol: a.symbol, palette: palette) {
            HStack {
                BunnyChips(options: Activity.allCases.map { (id: $0.rawValue, label: $0.label) }, selection: $activity)
                Spacer()
            }
            Group {
                if let s = slot {
                    Text("\(clock(s.start, tz)) to \(clock(s.end, tz))").font(.serif(26, .light))
                    Text(note(a)).font(.system(size: 12)).foregroundStyle(palette.inkSoft)
                } else {
                    Text("Nothing good left today").font(.serif(20, .light))
                    Text("Wet, windy, dark or the wrong temperature for the rest of the day.").font(.system(size: 12)).foregroundStyle(palette.inkSoft)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func note(_ a: Activity) -> String {
        switch a {
        case .walk: "Dry, daylight and not too cold or warm."
        case .run: "Dry, daylight and cool enough to run."
        case .laundry: "Dry and breezy: good for hanging washing outside."
        }
    }
}

/// "How did the bunny's outfit feel?" One answer a day nudges your comfort offset by half a degree.
struct ComfortVote: View {
    var palette: Palette
    @AppStorage(Outfit.comfortVoteKey, store: WeatherData.store) private var voted = ""
    @AppStorage(Outfit.comfortKey, store: WeatherData.store) private var offset = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        Group {
            if Outfit.votedToday() {
                Text(offset == 0 ? "Thanks, bunny is learning" : "Bunny remembers: you run \(offset < 0 ? "cold" : "warm")")
                    .font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(palette.ink.opacity(0.07), in: Capsule())
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            } else {
                HStack(spacing: 6) {
                    ForEach([("Outfit felt too cold", "snowflake", -0.5), ("Outfit felt just right", "checkmark", 0.0), ("Outfit felt too warm", "flame", 0.5)], id: \.0) { label, icon, step in
                        Button { withAnimation(bunnySpring(reduce)) { Outfit.vote(step) } } label: { Image(systemName: icon) }
                            .buttonStyle(BunnyIconStyle(size: 30)).help(label).accessibilityLabel(label)
                    }
                }
            }
        }
    }
}
