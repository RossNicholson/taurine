import AppKit

/// The menu bar icon: a can. Sealed when the Mac can sleep; cracked open and
/// full when it's kept awake, the drink going down as a timer runs out. A template image, so it follows the menu bar's colours.
enum MenuBarIcon {
    /// Steps the level moves in, so the icon only redraws now and then
    static let levels = 16

    /// - Parameter level: nil for a sealed can (off), else 0...1 full
    static func image(level: Double?) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            // A cylinder seen from a little above: an oval lid, straight sides,
            // a curved base. That roundness is what says "can", not "battery".
            let left: CGFloat = 3.6, right: CGFloat = 14.4, mid: CGFloat = 9
            let lidY: CGFloat = 14.0, lidDepth: CGFloat = 1.9, baseY: CGFloat = 3.0
            let lid = NSBezierPath(ovalIn: NSRect(x: left, y: lidY - lidDepth, width: right - left, height: lidDepth * 2))
            lid.lineWidth = 1.3
            lid.stroke()
            let sides = NSBezierPath()
            sides.move(to: NSPoint(x: left, y: lidY))
            sides.line(to: NSPoint(x: left, y: baseY))
            sides.curve(to: NSPoint(x: right, y: baseY), controlPoint1: NSPoint(x: left, y: baseY - 2.5),
                        controlPoint2: NSPoint(x: right, y: baseY - 2.5))
            sides.line(to: NSPoint(x: right, y: lidY))
            sides.lineWidth = 1.4
            sides.lineCapStyle = .round
            sides.lineJoinStyle = .round
            sides.stroke()

            if let level {
                // The ring pull, standing up off the lid
                let tab = NSBezierPath()
                tab.move(to: NSPoint(x: mid - 0.6, y: lidY))
                tab.line(to: NSPoint(x: mid + 2.6, y: 17.6))
                tab.lineWidth = 1.5
                tab.lineCapStyle = .round
                tab.stroke()

                // The drink, its surface an oval like the lid's, going down as time runs out
                let inLeft = left + 2.0, inRight = right - 2.0
                let lowest = baseY + 0.4, highest = lidY - lidDepth - 1.6
                let stepped = (min(1, max(0, level)) * Double(levels)).rounded(.up) / Double(levels)
                if stepped > 0 {
                    let surface = lowest + (highest - lowest) * stepped
                    let drink = NSBezierPath()
                    drink.move(to: NSPoint(x: inLeft, y: surface))
                    drink.line(to: NSPoint(x: inLeft, y: baseY + 0.2))
                    drink.curve(to: NSPoint(x: inRight, y: baseY + 0.2), controlPoint1: NSPoint(x: inLeft, y: baseY - 1.6),
                                controlPoint2: NSPoint(x: inRight, y: baseY - 1.6))
                    drink.line(to: NSPoint(x: inRight, y: surface))
                    // The front half of the surface oval
                    drink.curve(to: NSPoint(x: inLeft, y: surface), controlPoint1: NSPoint(x: inRight, y: surface - 1.3),
                                controlPoint2: NSPoint(x: inLeft, y: surface - 1.3))
                    drink.close()
                    drink.fill()
                    let top = NSBezierPath(ovalIn: NSRect(x: inLeft, y: surface - 1.0, width: inRight - inLeft, height: 2.0))
                    top.fill()
                }
            } else {
                // Sealed: the ring pull lies flat on the lid
                let tab = NSBezierPath(ovalIn: NSRect(x: mid - 2.2, y: lidY - 0.7, width: 4.4, height: 1.4))
                tab.fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = level == nil ? "Taurine: off" : "Taurine: keeping your Mac awake"
        return image
    }

    /// The level step for a fraction, to tell when the icon needs redrawing
    static func step(_ level: Double?) -> Int {
        guard let level else { return -1 }
        return Int((min(1, max(0, level)) * Double(levels)).rounded(.up))
    }
}
