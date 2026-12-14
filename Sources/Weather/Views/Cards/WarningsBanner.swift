import SwiftUI
import BunnSDK

/// Official warnings for the place, most severe first. Tap one to read the detail.
struct WarningsBanner: View {
    var warnings: [WeatherWarning]
    var tz: TimeZone
    var palette: Palette
    @State private var open: Set<String> = []

    var body: some View {
        VStack(spacing: 8) {
            ForEach(warnings.sorted { $0.level > $1.level }.prefix(3)) { w in
                let expanded = open.contains(w.id)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: w.level == .message ? "info.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(tint(w.level))
                        Text(w.title).font(.system(size: 14, weight: .semibold))
                        Spacer(minLength: 8)
                        Text(when(w)).font(.system(size: 12)).foregroundStyle(palette.inkSoft)
                        Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(palette.inkSoft)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    Text("\(w.level.label) · \(w.source)").font(.system(size: 11)).foregroundStyle(palette.inkSoft)
                    if expanded, !w.detail.isEmpty {
                        Text(w.detail).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                    }
                }
                .foregroundStyle(palette.ink)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(tint(w.level).opacity(0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint(w.level).opacity(0.55), lineWidth: 1))
                .contentShape(Rectangle())
                .onTapGesture { if expanded { open.remove(w.id) } else { open.insert(w.id) } }
                .accessibilityElement(children: .combine)
                .accessibilityHint(expanded ? "Hides details" : "Shows details")
                .accessibilityAddTraits(.isButton)
            }
        }
    }

    private func tint(_ l: WeatherWarning.Level) -> Color {
        switch l {
        case .message: palette.inkSoft
        case .yellow: Color(hex: 0xE2B33C)
        case .orange: Color(hex: 0xE07B2E)
        case .red: Color(hex: 0xC93A3A)
        }
    }

    private func when(_ w: WeatherWarning) -> String {
        let now = Date(), f = "EEE HH:mm"
        switch (w.start, w.end) {
        case (let s?, let e?) where s > now: return "\(clock(s, tz, f)) to \(clock(e, tz, clockDay(s, e, tz)))"
        case (_, let e?): return "until \(clock(e, tz, f))"
        case (let s?, nil) where s > now: return "from \(clock(s, tz, f))"
        default: return "now"
        }
    }

    /// Drop the weekday when both ends fall on the same day.
    private func clockDay(_ a: Date, _ b: Date, _ tz: TimeZone) -> String {
        var cal = Calendar.current; cal.timeZone = tz
        return cal.isDate(a, inSameDayAs: b) ? "HH:mm" : "EEE HH:mm"
    }
}
