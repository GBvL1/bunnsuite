import SwiftUI

/// Small pieces shared with the settings cards of downloaded apps.
public struct SettingsNote: View {
    public var text: String
    public var palette: Palette
    public var body: some View { Text(text).font(.callout).foregroundStyle(palette.inkSoft).fixedSize(horizontal: false, vertical: true) }
    public init(text: String, palette: Palette) { self.text = text; self.palette = palette }
}

public struct SettingsRow<C: View>: View {
    public var title: String
    public var control: C
    public var body: some View { HStack { Text(title); Spacer(minLength: 12); control } }
    public init(title: String, @ViewBuilder control: () -> C) { self.title = title; self.control = control() }
}
