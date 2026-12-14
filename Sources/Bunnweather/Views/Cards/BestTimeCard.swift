import SwiftUI

/// "Best time today" for a walk, a run or laundry, from the hours still ahead.
struct BestTimeCard: View {
    var f: Forecast
    var tz: TimeZone
    var palette: Palette
    @AppStorage("bestActivity") private var activity = Activity.walk.rawValue

    var body: some View {
        let a = Activity(rawValue: activity) ?? .walk
        let slot = BestTime.of(f, tz: tz, activity: a)
        Card(title: "Best time today", symbol: a.symbol, palette: palette) {
            HStack {
                PillPicker(options: Activity.allCases.map { ($0.rawValue, $0.label) }, selection: $activity, palette: palette)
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
    @AppStorage(Outfit.comfortVoteKey) private var voted = ""
    @AppStorage(Outfit.comfortKey) private var offset = 0.0

    var body: some View {
        HStack(spacing: 6) {
            if Outfit.votedToday() {
                Text(offset == 0 ? "Thanks, bunny is learning" : "Bunny remembers: you run \(offset < 0 ? "cold" : "warm")").font(.system(size: 11)).foregroundStyle(palette.inkSoft)
            } else {
                Text("Outfit felt").font(.system(size: 11)).foregroundStyle(palette.inkSoft)
                ForEach([("Too cold", -0.5), ("Just right", 0.0), ("Too warm", 0.5)], id: \.0) { label, step in
                    Button(label) { Outfit.vote(step) }
                        .font(.system(size: 11, weight: .medium)).buttonStyle(.plain)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(palette.ink.opacity(0.1), in: Capsule())
                }
            }
        }
        .padding(.top, 2)
    }
}
