import SwiftUI

// Page pieces every app page is built from (since 1.7): the gradient, the centred column, the header, the hero card and the glass.
// Bunnfall and Bunnclock keep their own copies for now.

public extension View {
    /// The house glass: soft material, the palette's tint and a hairline. `Card` and the hero use it.
    func bunnyGlass(_ palette: Palette, radius: CGFloat = 18) -> some View {
        background {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            shape.fill(.ultraThinMaterial.opacity(0.35))
            shape.fill(palette.glass)
            shape.strokeBorder(palette.ink.opacity(0.1), lineWidth: 0.5)
        }
    }

    /// A short hop whenever `trigger` changes (a tick, a start, a new day), for a bunny or anything that should react. None with Reduce Motion.
    func bunnyHop<T: Equatable>(_ trigger: T) -> some View { modifier(BunnyHop(trigger: trigger)) }
}

private struct BunnyHop<T: Equatable>: ViewModifier {
    var trigger: T
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        if reduce { content } else {
            content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { v, y in v.offset(y: y) } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(-12, duration: 0.15)
                    SpringKeyframe(0, duration: 0.45, spring: .bouncy)
                }
            }
        }
    }
}

/// The whole page: sky gradient, ink and control colours for the palette, a header, and a centred column (900 pt) that scrolls.
public struct BunnyPage<Header: View, Content: View>: View {
    public var palette: Palette
    public var header: Header
    public var content: Content
    public init(palette: Palette, @ViewBuilder header: () -> Header, @ViewBuilder content: () -> Content) {
        self.palette = palette; self.header = header(); self.content = content()
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header.frame(maxWidth: 900).padding(.horizontal, 24).frame(maxWidth: .infinity)
            ScrollView {
                VStack(spacing: 14) { content }
                    .frame(maxWidth: 900)
                    .padding(.horizontal, 24).padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
        }
        .padding(.top, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(LinearGradient(colors: [palette.top, palette.bottom], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(palette.ink)
        .environment(\.bunnyInk, palette.ink)
        .environment(\.colorScheme, palette.isLight ? .light : .dark)
    }
}

/// Mascot, serif title, an optional one-line status under it, and the page's one main action on the right.
public struct BunnyHeader<Trailing: View>: View {
    public var title: String
    public var mascot: Mascot?
    public var subtitle: String?
    public var palette: Palette
    public var trailing: Trailing
    public init(_ title: String, mascot: Mascot?, subtitle: String? = nil, palette: Palette, @ViewBuilder trailing: () -> Trailing) {
        self.title = title; self.mascot = mascot; self.subtitle = subtitle; self.palette = palette; self.trailing = trailing()
    }
    public var body: some View {
        HStack(spacing: 12) {
            BunnyMascot(mascot).frame(width: 34, height: 41)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.serif(26, .semibold))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(palette.inkSoft)
                        .lineLimit(1).transition(.opacity)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .animation(.easeOut(duration: 0.18), value: subtitle)
    }
}

public extension BunnyHeader where Trailing == EmptyView {
    init(_ title: String, mascot: Mascot?, subtitle: String? = nil, palette: Palette) {
        self.init(title, mascot: mascot, subtitle: subtitle, palette: palette) { EmptyView() }
    }
}

/// Two cards side by side when each gets 340 pt, stacked when not.
public struct BunnyPair<A: View, B: View>: View {
    public var a: A
    public var b: B
    public init(@ViewBuilder _ a: () -> A, @ViewBuilder _ b: () -> B) { self.a = a(); self.b = b() }
    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 14) { a.frame(minWidth: 340); b.frame(minWidth: 340) }
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 14) { a; b }
        }
    }
}

/// The big glass card at the top of a page: a bunny on the left, what is going on on the right.
public struct BunnyHero<Bunny: View, Text_: View>: View {
    public var palette: Palette
    public var bunny: Bunny
    public var text: Text_
    public init(palette: Palette, @ViewBuilder bunny: () -> Bunny, @ViewBuilder text: () -> Text_) {
        self.palette = palette; self.bunny = bunny(); self.text = text()
    }
    public var body: some View {
        HStack(spacing: 22) {
            bunny.frame(width: 100, height: 120)
            VStack(alignment: .leading, spacing: 4) { text }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .bunnyGlass(palette, radius: 22)
        .accessibilityElement(children: .combine)
    }
}

/// A month grid in the house glass and gold, in place of the system calendar. Arrow keys move the day.
public struct BunnyDatePicker: View {
    @Binding public var selection: Date
    @State private var month: Date
    @Environment(\.bunnyInk) private var ink
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let cal = Calendar.current

    public init(selection: Binding<Date>) {
        _selection = selection
        _month = State(initialValue: Calendar.current.dateInterval(of: .month, for: selection.wrappedValue)?.start ?? selection.wrappedValue)
    }

    private var days: [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: month), let first = cal.dateInterval(of: .month, for: month)?.start else { return [] }
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead) + range.compactMap { cal.date(byAdding: .day, value: $0 - 1, to: first) }
    }
    private var weekdays: [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols, f = cal.firstWeekday - 1
        return Array(s[f...] + s[..<f])
    }

    public var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(month.formatted(.dateTime.month(.wide).year())).font(.serif(16, .semibold)).contentTransition(.numericText())
                Spacer()
                Button { step(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(BunnyIconStyle()).accessibilityLabel("Previous month")
                Button { step(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(BunnyIconStyle()).accessibilityLabel("Next month")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, d in
                    Text(d).font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(ink.opacity(0.55)).frame(height: 18)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                    if let d { day(d) } else { Color.clear.frame(height: 32) }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ink.opacity(0.07)))
        .focusable()
        .onKeyPress(.leftArrow) { move(-1); return .handled }
        .onKeyPress(.rightArrow) { move(1); return .handled }
        .onKeyPress(.upArrow) { move(-7); return .handled }
        .onKeyPress(.downArrow) { move(7); return .handled }
    }

    private func day(_ d: Date) -> some View {
        let picked = cal.isDate(d, inSameDayAs: selection), today = cal.isDateInToday(d)
        return Button { withAnimation(bunnySpring(reduce)) { selection = d } } label: {
            Text("\(cal.component(.day, from: d))")
                .font(.system(size: 13, weight: picked ? .bold : .medium, design: .rounded))
                .foregroundStyle(picked ? Palette.navy : ink)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background {
                    if picked { Circle().fill(Palette.gold) }
                    else if today { Circle().strokeBorder(Palette.gold, lineWidth: 1.5) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.88))
        .accessibilityLabel(d.formatted(.dateTime.weekday(.wide).day().month(.wide))).accessibilityAddTraits(picked ? .isSelected : [])
    }

    private func step(_ n: Int) {
        guard let m = cal.date(byAdding: .month, value: n, to: month) else { return }
        withAnimation(bunnySpring(reduce)) { month = m }
    }
    private func move(_ n: Int) {
        guard let d = cal.date(byAdding: .day, value: n, to: selection) else { return }
        withAnimation(bunnySpring(reduce)) {
            selection = d
            if !cal.isDate(d, equalTo: month, toGranularity: .month) { month = cal.dateInterval(of: .month, for: d)?.start ?? d }
        }
    }
}
