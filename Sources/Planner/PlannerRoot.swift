import SwiftUI

/// Entry view for the Planner tab: one day of every calendar, the next event on top.
struct PlannerRoot: View {
    private let store = CalendarStore.shared
    private let p = Palette.make(.night, .clear)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            switch store.access {
            case .granted: content
            case .unknown: message("Shall I peek at your calendar?", "Bunnsuite reads your calendars (Apple, and Google once added in macOS Calendar) to show the day and the next event. Nothing leaves your Mac except the weather lookup for event places.", button: ("Allow calendar access", { Task { await store.requestAccess() } }))
            case .denied: message("The bunny can't see your calendar", "Calendar access is off for Bunnsuite. Turn it on in System Settings, under Privacy and Security, then Calendars.", button: ("Open System Settings", {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) }))
            }
        }
        .padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(p.ink)
        .background(LinearGradient(colors: [p.top, p.bottom], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
        .onAppear { store.startIfAuthorized() }
    }

    // MARK: Header

    private var header: some View {
        let cal = Calendar.current
        return HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(SuiteApp.planner.title).font(.serif(13, .medium)).foregroundStyle(p.inkSoft)
                Text(cal.isDateInToday(store.day) ? "Today" : store.day.formatted(.dateTime.weekday(.wide))).font(.serif(30, .semibold))
                Text(store.day.formatted(.dateTime.day().month(.wide).year())).font(.serif(14)).foregroundStyle(p.inkSoft)
            }
            Spacer()
            if store.access == .granted {
                HStack(spacing: 4) {
                    stepper("chevron.left", "Previous day", -1)
                    Button("Today") { store.day = cal.startOfDay(for: Date()) }
                        .buttonStyle(.plain).font(.serif(13, .medium)).padding(.horizontal, 12).padding(.vertical, 5)
                        .background(Capsule().fill(p.ink.opacity(0.1)))
                        .disabled(cal.isDateInToday(store.day))
                    stepper("chevron.right", "Next day", 1)
                }
            }
        }
    }

    private func stepper(_ symbol: String, _ label: String, _ by: Int) -> some View {
        Button { store.day = Calendar.current.date(byAdding: .day, value: by, to: store.day) ?? store.day } label: {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).frame(width: 28, height: 26)
                .background(Capsule().fill(p.ink.opacity(0.1))).contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityLabel(label)
    }

    // MARK: States

    private func message(_ title: String, _ detail: String, button: (String, () -> Void)) -> some View {
        VStack(spacing: 12) {
            BunnyView(pose: .sit, wear: [.none]).frame(width: 90, height: 108).accessibilityHidden(true)
            Text(title).font(.serif(20, .semibold))
            Text(detail).font(.serif(14)).foregroundStyle(p.inkSoft).multilineTextAlignment(.center).frame(maxWidth: 420)
            Button(button.0, action: button.1).buttonStyle(.borderedProminent).tint(Palette.burgundy)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Day

    @ViewBuilder private var content: some View {
        let next = store.upcoming.first
        let allDay = store.dayEvents.filter(\.allDay), timed = store.dayEvents.filter { !$0.allDay }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let next { nextCard(next) }
                if !allDay.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(allDay) { e in
                            HStack(spacing: 8) {
                                dot(e.hex)
                                Text(e.title).font(.serif(14, .medium)).lineLimit(1)
                                Spacer(minLength: 0)
                                Text("All day").font(.serif(12)).foregroundStyle(p.inkSoft)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(hex: UInt32(e.hex)).opacity(0.18)))
                        }
                    }
                }
                if timed.isEmpty {
                    VStack(spacing: 8) {
                        BunnyView(pose: .sleep).frame(width: 110, height: 100).accessibilityHidden(true)
                        Text(allDay.isEmpty ? "Nothing planned. Hop about." : "Nothing timed. A quiet day.").font(.serif(15)).foregroundStyle(p.inkSoft)
                    }
                    .frame(maxWidth: .infinity).padding(.top, 30)
                } else {
                    VStack(spacing: 0) {
                        ForEach(timed) { e in
                            row(e, isNext: e.id == next?.id)
                            if e.id != timed.last?.id { Hairline(color: p.ink) }
                        }
                    }
                    .padding(.vertical, 4).padding(.horizontal, 6)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(p.glass).strokeBorder(p.ink.opacity(0.1), lineWidth: 0.5))
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func nextCard(_ e: PlannerEvent) -> some View {
        HStack(spacing: 14) {
            BunnyView(pose: .sit, wear: [.none]).frame(width: 54, height: 65).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(e.start <= Date() ? "Happening now" : "Next up").font(.serif(12.5, .medium)).foregroundStyle(Palette.gold)
                Text(e.title).font(.serif(20, .semibold)).lineLimit(2)
                HStack(spacing: 6) {
                    Text(timeRange(e)).monospacedDigit()
                    if e.start > Date() { Text("·"); Text(e.start, style: .relative) }
                    if let l = Planner.shortLocation(e.location) { Text("·"); Text(l).lineLimit(1) }
                }
                .font(.serif(13)).foregroundStyle(p.inkSoft)
            }
            Spacer(minLength: 0)
            weatherBadge(e, size: 15)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(hex: UInt32(e.hex)).opacity(0.16))
            .strokeBorder(Palette.gold.opacity(0.5), lineWidth: 0.75))
    }

    private func row(_ e: PlannerEvent, isNext: Bool) -> some View {
        let over = e.end <= Date()
        return HStack(spacing: 12) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(e.start.formatted(date: .omitted, time: .shortened)).font(.serif(14, .medium))
                Text(e.end.formatted(date: .omitted, time: .shortened)).font(.serif(11.5)).foregroundStyle(p.inkSoft)
            }
            .monospacedDigit().frame(width: 72, alignment: .trailing)
            Capsule().fill(Color(hex: UInt32(e.hex))).frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.title).font(.serif(15.5, isNext ? .semibold : .regular)).lineLimit(2)
                HStack(spacing: 5) {
                    dot(e.hex, size: 6)
                    Text(e.calendar)
                    if let l = Planner.shortLocation(e.location) { Image(systemName: "mappin.and.ellipse").font(.system(size: 10)); Text(l).lineLimit(1) }
                }
                .font(.serif(12)).foregroundStyle(p.inkSoft)
            }
            Spacer(minLength: 0)
            weatherBadge(e, size: 14)
        }
        .padding(.horizontal, 10).padding(.vertical, 10)
        .background { if isNext { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.gold.opacity(0.14)) } }
        .opacity(over ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func weatherBadge(_ e: PlannerEvent, size: CGFloat) -> some View {
        if let w = store.weather[e.id] {
            HStack(spacing: 5) {
                Image(systemName: w.symbol).symbolRenderingMode(.multicolor).font(.system(size: size))
                Text(deg(w.temp)).font(.serif(size, .medium)).monospacedDigit()
            }
            .accessibilityLabel("Forecast \(deg(w.temp))")
        }
    }

    private func dot(_ hex: Int, size: CGFloat = 8) -> some View {
        Circle().fill(Color(hex: UInt32(hex))).frame(width: size, height: size)
    }

    private func timeRange(_ e: PlannerEvent) -> String {
        "\(e.start.formatted(date: .omitted, time: .shortened)) – \(e.end.formatted(date: .omitted, time: .shortened))"
    }
}
