import SwiftUI

/// Springs shared by the playful controls. Reduce Motion drops the bounce and squish.
public func bunnySpring(_ reduce: Bool) -> Animation? { reduce ? .easeOut(duration: 0.12) : .spring(duration: 0.32, bounce: 0.35) }

/// Chunky pill switch. The knob slides with a bounce, squishes while pressed and grows tiny ears when on.
public struct BunnyToggle: View {
    @Binding public var isOn: Bool
    public var title: String? = nil
    public var subtitle: String? = nil
    public var enabled = true
    @Environment(\.accessibilityReduceMotion) private var reduce

    public var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 12) {
                if let title {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                        if let subtitle { Text(subtitle).font(.caption).opacity(0.6).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer(minLength: 8)
                }
                Switch(isOn: isOn, reduce: reduce)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.98))
        .opacity(enabled ? 1 : 0.45)
        .disabled(!enabled)
        .animation(bunnySpring(reduce), value: isOn)
        .accessibilityLabel(title ?? "Switch")
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }

    /// Reads the press state from the enclosing button style through the environment.
    private struct Switch: View {
        var isOn: Bool
        var reduce: Bool
        @Environment(\.bunnyPressed) private var pressed
        @Environment(\.bunnyInk) private var ink
        var body: some View {
            let w: CGFloat = 50, h: CGFloat = 28, k: CGFloat = 22
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? Palette.gold : ink.opacity(0.14))
                    .overlay(Capsule().strokeBorder(ink.opacity(isOn ? 0.0 : 0.12), lineWidth: 1))
                knob(k)
                    .frame(width: pressed && !reduce ? k + 8 : k, height: k)
                    .padding(3)
            }
            .frame(width: w, height: h)
        }
        private func knob(_ k: CGFloat) -> some View {
            ZStack {
                Capsule().fill(Palette.creamBase).shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                // Ears peek out of the top edge only while on.
                HStack(spacing: 5) {
                    ear.rotationEffect(.degrees(-8)); ear.rotationEffect(.degrees(8))
                }
                .offset(y: -k / 2 - 1)
                .scaleEffect(isOn ? 1 : 0.01, anchor: .bottom)
                .opacity(isOn ? 1 : 0)
            }
        }
        private var ear: some View {
            Capsule().fill(Palette.creamBase).frame(width: 4.5, height: 9)
                .overlay(Capsule().fill(Palette.blush.opacity(0.8)).frame(width: 1.8, height: 5.5))
        }
    }
    public init(isOn: Binding<Bool>, title: String? = nil, subtitle: String? = nil, enabled: Bool = true) {
        self._isOn = isOn; self.title = title; self.subtitle = subtitle; self.enabled = enabled
    }
}

/// Sliding selector: a gold pill glides under the chosen option.
public struct BunnyChips<ID: Hashable>: View {
    public var options: [(id: ID, label: String)]
    @Binding public var selection: ID
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.bunnyInk) private var ink

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.id) { o in
                Button { withAnimation(bunnySpring(reduce)) { selection = o.id } } label: {
                    Text(o.label).font(.system(size: 13, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .foregroundStyle(selection == o.id ? Palette.navy : ink.opacity(0.75))
                        .background {
                            if selection == o.id { Capsule().fill(Palette.gold).matchedGeometryEffect(id: "chip", in: ns) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(PressStyle(scale: 0.92))
                .accessibilityAddTraits(selection == o.id ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .background(Capsule().fill(ink.opacity(0.09)))
        .fixedSize()
    }
    public init(options: [(id: ID, label: String)], selection: Binding<ID>) { self.options = options; self._selection = selection }
}

/// Soft pill button that dips when pressed. `prominent` is the one gold main action on a screen.
public struct BunnyButtonStyle: ButtonStyle {
    public var destructive = false
    public var prominent = false
    public init(destructive: Bool = false, prominent: Bool = false) { self.destructive = destructive; self.prominent = prominent }
    @Environment(\.isEnabled) private var enabled
    @Environment(\.bunnyInk) private var ink
    public func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed
        configuration.label
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundStyle(prominent ? Palette.navy : destructive ? Color(hex: 0xFF9C94) : ink.opacity(0.92))
            .background(Capsule().fill(fill(down)))
            .modifier(HoverLift())
            .scaleEffect(down ? 0.95 : 1)
            .opacity(enabled ? 1 : 0.4)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: down)
    }
    private func fill(_ down: Bool) -> Color {
        if prominent { return Palette.gold.opacity(down ? 0.8 : 1) }
        if destructive { return Color(hex: 0xE5584D).opacity(down ? 0.3 : 0.18) }
        return ink.opacity(down ? 0.2 : 0.11)
    }
}

/// Text field in the same soft glass as the buttons, with a gold ring while typing.
public struct BunnyField: View {
    public var placeholder: String
    @Binding public var text: String
    public var mono = false
    public var centered = false
    public var autofocus = false
    public var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool
    @Environment(\.bunnyInk) private var ink

    public var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(mono ? .system(size: 15, weight: .medium, design: .monospaced) : .system(size: 13, weight: .medium, design: .rounded))
            .multilineTextAlignment(centered ? .center : .leading)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(ink)
            .background(Capsule().fill(ink.opacity(focused ? 0.14 : 0.09)))
            .overlay(Capsule().strokeBorder(Palette.gold.opacity(focused ? 0.9 : 0), lineWidth: 1.5))
            .focused($focused)
            .animation(.easeOut(duration: 0.15), value: focused)
            .onAppear { if autofocus { focused = true } }
            .onSubmit(onSubmit)
    }
    public init(placeholder: String, text: Binding<String>, mono: Bool = false, centered: Bool = false, autofocus: Bool = false, onSubmit: @escaping () -> Void = {}) {
        self.placeholder = placeholder; self._text = text; self.mono = mono; self.centered = centered; self.autofocus = autofocus; self.onSubmit = onSubmit
    }
}

/// Round icon button in the same soft glass and spring as `BunnyButtonStyle`.
public struct BunnyIconStyle: ButtonStyle {
    public var size: CGFloat = 28
    public var prominent = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.bunnyInk) private var ink
    public func makeBody(configuration c: Configuration) -> some View {
        c.label
            .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
            .foregroundStyle(prominent ? Palette.navy : ink.opacity(0.92))
            .frame(width: size, height: size)
            .background(Circle().fill(prominent ? Palette.gold.opacity(c.isPressed ? 0.8 : 1) : ink.opacity(c.isPressed ? 0.2 : 0.11)))
            .contentShape(Circle())
            .modifier(HoverLift())
            .scaleEffect(c.isPressed ? 0.9 : 1)
            .opacity(enabled ? 1 : 0.4)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: c.isPressed)
    }
    public init(size: CGFloat = 28, prominent: Bool = false) { self.size = size; self.prominent = prominent }
}

/// Press feedback that also tells children (the toggle knob) they are pressed.
public struct PressStyle: ButtonStyle {
    public var scale = 0.96
    public init(scale: Double = 0.96) { self.scale = scale }
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.bunnyPressed, configuration.isPressed)
            .modifier(HoverLift())
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

/// Every house control lifts a little under the pointer (since 1.6). None with Reduce Motion, nothing while disabled.
private struct HoverLift: ViewModifier {
    @State private var over = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        content
            .scaleEffect(over && enabled && !reduce ? 1.03 : 1)
            .brightness(over && enabled ? 0.04 : 0)
            .animation(.spring(duration: 0.22, bounce: 0.4), value: over)
            .onHover { over = $0 }
    }
}

private struct PressedKey: EnvironmentKey { static let defaultValue = false }
private struct InkKey: EnvironmentKey { static let defaultValue = Color.white }
extension EnvironmentValues {
    public var bunnyPressed: Bool { get { self[PressedKey.self] } set { self[PressedKey.self] = newValue } }
    /// The text/glass colour the bunny controls draw in. White on the suite's navy pages; Bunnweather passes its sky's ink.
    public var bunnyInk: Color { get { self[InkKey.self] } set { self[InkKey.self] = newValue } }
}

/// `−  value  +` in the house glass. Replaces the system Stepper. Since 1.5.
public struct BunnyStepper: View {
    @Binding public var value: Int
    public var range: ClosedRange<Int>
    public var step: Int
    public var format: (Int) -> String
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.bunnyInk) private var ink

    public var body: some View {
        HStack(spacing: 8) {
            Button { move(-step) } label: { Image(systemName: "minus") }
                .buttonStyle(BunnyIconStyle(size: 26)).disabled(value <= range.lowerBound).accessibilityLabel("Less")
            Text(format(value))
                .font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(ink).frame(minWidth: 56)
                .contentTransition(.numericText(value: Double(value)))
            Button { move(step) } label: { Image(systemName: "plus") }
                .buttonStyle(BunnyIconStyle(size: 26)).disabled(value >= range.upperBound).accessibilityLabel("More")
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityValue(format(value))
    }
    private func move(_ d: Int) { withAnimation(bunnySpring(reduce)) { value = min(max(value + d, range.lowerBound), range.upperBound) } }
    public init(value: Binding<Int>, in range: ClosedRange<Int>, step: Int = 1, format: @escaping (Int) -> String = { "\($0)" }) {
        self._value = value; self.range = range; self.step = step; self.format = format
    }
}

/// A pop-up list in a house capsule, for choices too long for `BunnyChips`. Since 1.5.
public struct BunnyMenu<ID: Hashable>: View {
    public var options: [(id: ID, label: String)]
    @Binding public var selection: ID
    @Environment(\.bunnyInk) private var ink

    public var body: some View {
        Menu {
            ForEach(options, id: \.id) { o in
                Button { selection = o.id } label: { if o.id == selection { Label(o.label, systemImage: "checkmark") } else { Text(o.label) } }
            }
        } label: {
            HStack(spacing: 6) {
                Text(options.first { $0.id == selection }?.label ?? "Choose").lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.6)
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundStyle(ink.opacity(0.92))
            .background(Capsule().fill(ink.opacity(0.11)))
            .contentShape(Capsule())
        }
        .menuStyle(.button).buttonStyle(PressStyle(scale: 0.96)).menuIndicator(.hidden).fixedSize()
    }
    public init(options: [(id: ID, label: String)], selection: Binding<ID>) { self.options = options; self._selection = selection }
}

/// `BunnyField` for passwords. Since 1.5.
public struct BunnySecureField: View {
    public var placeholder: String
    @Binding public var text: String
    public var onSubmit: () -> Void = {}
    @FocusState private var focused: Bool
    @Environment(\.bunnyInk) private var ink

    public var body: some View {
        SecureField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(ink)
            .background(Capsule().fill(ink.opacity(focused ? 0.14 : 0.09)))
            .overlay(Capsule().strokeBorder(Palette.gold.opacity(focused ? 0.9 : 0), lineWidth: 1.5))
            .focused($focused)
            .animation(.easeOut(duration: 0.15), value: focused)
            .onSubmit(onSubmit)
    }
    public init(placeholder: String, text: Binding<String>, onSubmit: @escaping () -> Void = {}) {
        self.placeholder = placeholder; self._text = text; self.onSubmit = onSubmit
    }
}
