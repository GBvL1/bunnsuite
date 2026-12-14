import SwiftUI
import AppKit

/// A bunny head as a template image, so macOS tints it for light and dark menu bars.
public let bunnMenuGlyph: NSImage = {
    let img = NSImage(size: NSSize(width: 16, height: 17), flipped: true) { _ in
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: 3.4, y: 0, width: 3.8, height: 10)).fill()
        NSBezierPath(ovalIn: NSRect(x: 8.8, y: 0, width: 3.8, height: 10)).fill()
        NSBezierPath(ovalIn: NSRect(x: 2, y: 6.5, width: 12, height: 10)).fill()
        return true
    }
    img.isTemplate = true
    return img
}()
