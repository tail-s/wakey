import AppKit
import SwiftUI
import WakeyCore

/// Colors taken from the Wakey icon.
enum Brand {
    static let navy = Color(red: 0x2E / 255, green: 0x32 / 255, blue: 0x70 / 255)
    static let navyDark = Color(red: 0x36 / 255, green: 0x3B / 255, blue: 0x8C / 255)
    static let accent = Color(red: 0x4F / 255, green: 0x55 / 255, blue: 0xD8 / 255)
    static let lavender = Color(red: 0xA9 / 255, green: 0xAD / 255, blue: 0xF7 / 255)

    static func hero(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? navyDark : navy
    }

    /// Text for "working" and "installed" badges: system green on its own 15% tint is 1.8:1 in light mode.
    static let goodText = adaptive(light: NSColor(srgbRed: 0x17 / 255, green: 0x69 / 255, blue: 0x2E / 255, alpha: 1), dark: .systemGreen)
    /// Text for error captions: system red on the grouped form background is 3.2:1 in light mode.
    static let errorText = adaptive(light: NSColor(srgbRed: 0xC2 / 255, green: 0x27 / 255, blue: 0x1D / 255, alpha: 1), dark: .systemRed)
    /// Text for "needs your action": a darker orange, as system orange text on white is 2.3:1.
    static let attentionText = adaptive(light: NSColor(srgbRed: 0x9A / 255, green: 0x5B / 255, blue: 0, alpha: 1), dark: .systemOrange)

    static let repositoryURL = URL(string: "https://github.com/tail-s/wakey")!

    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }

    /// The app icon from the bundle, or the generic one when run with `swift run`.
    static var appIcon: NSImage {
        if let url = Bundle.main.url(forResource: "WakeyIcon", withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return NSApplication.shared.applicationIconImage ?? NSImage()
    }
}

struct AppIconView: View {
    var size: CGFloat

    var body: some View {
        Image(nsImage: Brand.appIcon)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Moon, "z" and a slash, drawn as a template image so macOS tints it for the menu bar.
/// Each state has a shape of its own, so it reads alone in the menu bar (see `MenuBarPresence`):
/// holding has the slash ("no sleep"), armed is moon and "z", off is a crescent outline, and attention
/// puts a "!" where the lid mode dot goes. With `text` (the time left on the timer), the text is drawn
/// to the right of the icon in the same ink.
enum MenuBarIcon {
    private static let moon = NSRect(x: 1.6, y: 1.4, width: 13.2, height: 13.2)
    /// Cut out of the moon's upper right to make the crescent.
    private static let bite = NSRect(x: 6.2, y: 5.6, width: 11, height: 11)

    static func image(presence: MenuBarPresence, lidMode: Bool, text: String? = nil, description: String = "Wakey") -> NSImage {
        let ink = NSColor.black
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
            .foregroundColor: ink
        ]
        let label = text.map { NSAttributedString(string: $0, attributes: attributes) }
        let textWidth = label.map { ceil($0.size().width) + 4 } ?? 0
        let image = NSImage(size: NSSize(width: 18 + textWidth, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current else { return false }
            if let label {
                let height = label.size().height
                label.draw(at: NSPoint(x: 22, y: (18 - height) / 2))
            }
            ink.setFill()
            ink.setStroke()
            drawCrescent(in: context, outline: presence == .off)
            guard presence != .off else { return true }
            if presence == .holding { drawSlash(in: context) }
            drawZ()
            if presence == .attention {
                drawExclamation()
            } else if lidMode {
                NSBezierPath(ovalIn: NSRect(x: 14.2, y: 0.6, width: 3.2, height: 3.2)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }

    private static func drawCrescent(in context: NSGraphicsContext, outline: Bool) {
        NSBezierPath(ovalIn: moon).fill()
        context.compositingOperation = .clear
        NSBezierPath(ovalIn: bite).fill()
        context.compositingOperation = .sourceOver
        guard outline else { return }
        // Clear the inside, leaving a 1.3 pt line: the moon shrunk by that much, outside the bite grown by it.
        let width: CGFloat = 1.3
        context.saveGraphicsState()
        let outsideBite = NSBezierPath(rect: NSRect(x: -1, y: -1, width: 20, height: 20))
        outsideBite.appendOval(in: bite.insetBy(dx: -width, dy: -width))
        outsideBite.windingRule = .evenOdd
        outsideBite.addClip()
        context.compositingOperation = .clear
        NSBezierPath(ovalIn: moon.insetBy(dx: width, dy: width)).fill()
        context.restoreGraphicsState()
    }

    /// In the upper right, small enough to stay clear of the gap around the slash.
    private static func drawZ() {
        let z = NSBezierPath()
        z.lineWidth = 1.4
        z.lineCapStyle = .round
        z.lineJoinStyle = .round
        z.move(to: NSPoint(x: 10.4, y: 17.2))
        z.line(to: NSPoint(x: 13.4, y: 17.2))
        z.line(to: NSPoint(x: 10.4, y: 13.2))
        z.line(to: NSPoint(x: 13.4, y: 13.2))
        z.stroke()
    }

    /// Across the moon, with a gap cut around it.
    private static func drawSlash(in context: NSGraphicsContext) {
        let slash = NSBezierPath()
        slash.move(to: NSPoint(x: 2.2, y: 2.6))
        slash.line(to: NSPoint(x: 15.8, y: 11.4))
        slash.lineCapStyle = .round
        context.compositingOperation = .clear
        slash.lineWidth = 4
        slash.stroke()
        context.compositingOperation = .sourceOver
        slash.lineWidth = 1.8
        slash.stroke()
    }

    /// Right of the moon, on the lid mode dot's spot. A "!" inside a round badge blurs into an "0" at 1x.
    private static func drawExclamation() {
        let bar = NSBezierPath()
        bar.lineWidth = 1.8
        bar.lineCapStyle = .round
        bar.move(to: NSPoint(x: 16.6, y: 5.0))
        bar.line(to: NSPoint(x: 16.6, y: 9.4))
        bar.stroke()
        NSBezierPath(ovalIn: NSRect(x: 15.65, y: 1.2, width: 1.9, height: 1.9)).fill()
    }
}
