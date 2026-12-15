import SwiftUI
import AppKit

/// Click outside a sheet to close it. Put it on the sheet's content: `.sheet(item: $x) { Detail().dismissOnOutsideClick() }`.
/// The system sheet blocks and beeps at clicks on the window behind; this catches that click and dismisses instead (and swallows it,
/// so it cannot also press whatever was behind). Since 1.5.
public extension View {
    func dismissOnOutsideClick() -> some View { modifier(OutsideClickDismiss()) }
}

private struct OutsideClickDismiss: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var holder = Holder()

    final class Holder { var window: NSWindow?; var monitor: Any? }

    func body(content: Content) -> some View {
        content
            .background(WindowReader { holder.window = $0 })
            .onAppear {
                guard holder.monitor == nil else { return }
                let h = holder, close = dismiss
                holder.monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { e in
                    guard let sheet = h.window, sheet.isSheet, let parent = sheet.sheetParent, e.window === parent else { return e }
                    MainActor.assumeIsolated { close() }
                    return nil
                }
            }
            .onDisappear {
                if let m = holder.monitor { NSEvent.removeMonitor(m) }
                holder.monitor = nil
            }
    }
}

private struct WindowReader: NSViewRepresentable {
    var found: (NSWindow?) -> Void
    func makeNSView(context: Context) -> NSView { let v = NSView(); DispatchQueue.main.async { found(v.window) }; return v }
    func updateNSView(_ v: NSView, context: Context) { DispatchQueue.main.async { found(v.window) } }
}
