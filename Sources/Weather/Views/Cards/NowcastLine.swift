import SwiftUI
import Charts
import BunnSDK

/// "Rain starts in 12 min" with a 2 h bar sketch. Hidden when the next two hours are dry.
struct NowcastLine: View {
    var nowcast: Nowcast
    var palette: Palette

    var body: some View {
        // Re-evaluated every 30 s so the countdown stays true between fetches.
        TimelineView(.periodic(from: .now, by: 30)) { tl in
            if let line = nowcast.line(tl.date) {
                VStack(spacing: 5) {
                    Label(line, systemImage: "cloud.rain").font(.system(size: 13, weight: .medium))
                    sketch(tl.date)
                }
                .foregroundStyle(palette.ink)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(palette.ink.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.top, 6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(line)
            }
        }
    }

    private func sketch(_ now: Date) -> some View {
        let steps = Array(nowcast.upcoming(now).enumerated())
        let top = max(1.0, steps.map(\.element.rate).max() ?? 1)
        let width = max(2, 150 / CGFloat(max(steps.count, 1)))   // fixed: a ratio width collapses on a numeric axis
        return Chart(steps, id: \.offset) { i, s in
            // Dry steps keep a faint stub so the two-hour span still reads.
            BarMark(x: .value("Step", i), y: .value("mm/h", max(s.rate, 0.06 * top)), width: .fixed(width))
                .foregroundStyle(palette.accent.opacity(s.rate >= Nowcast.wet ? 1 : 0.3))
                .clipShape(RoundedRectangle(cornerRadius: 1.5))
        }
        .chartXScale(domain: -0.5...(Double(steps.count) - 0.5))
        .chartYScale(domain: 0...top)
        .chartXAxis(.hidden).chartYAxis(.hidden)
        .frame(width: 170, height: 22)
    }
}
