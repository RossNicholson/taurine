import SwiftUI

/// Taurine's mascot: a can of energy drink with a face, drawn in the
/// rubber-hose style of BrewDock's mug and Repo Radar's dish: thick ink
/// outlines, pastel fills, big eyes. Asleep with its ring pull down when the
/// Mac can sleep; wide awake and cracked open, fizzing, when it's kept awake.
struct Mascot: View {
    enum Mood { case sleepy, awake }

    var mood: Mood = .awake
    var size: CGFloat = 72
    var disc: Color? = AppColors.butter
    /// 0...1: how far the bubbles have risen, for the fizzing animation
    var fizz: Double = 0.35
    /// Little "z"s beside a sleepy can
    var snores = true

    static let ink = Color(hex: 0x232428)
    static let can = Color(hex: 0xC3C7F6)          // periwinkle
    static let canShade = Color(hex: 0xA9AEEC)
        static let bolt = Color(hex: 0xEE9C86)         // coral: the stripe and tongue
    static let metal = Color(hex: 0xE6E8EE)
    static let metalShade = Color(hex: 0xC9CDD6)
    static let blush = Color(hex: 0xF6C3B4)

    var body: some View {
        Canvas { context, canvasSize in
            // Draw in a 100×100 space
            let scale = min(canvasSize.width, canvasSize.height) / 100
            context.scaleBy(x: scale, y: scale)
            draw(in: &context)
        }
        .frame(width: size, height: size)
        .background { if let disc { Circle().fill(disc) } }
        .accessibilityHidden(true)
    }

    private func draw(in context: inout GraphicsContext) {
        let ink = Self.ink
        let outline = StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
        let open = mood == .awake

        // Bubbles rising out of the opening
        if open {
            for (index, base) in [(0, 0.0), (1, 0.45), (2, 0.75)] {
                let t = (fizz + base).truncatingRemainder(dividingBy: 1)
                let x = 52 + [0.0, -5, 5][index] + sin((t + base) * .pi * 2) * 1.5
                let y = 11 - t * 10
                let r = 1.6 + Double(index % 2) * 0.6
                let bubble = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                context.stroke(bubble, with: .color(ink.opacity(1 - t * 0.7)), lineWidth: 1.4)
            }
        }

        // A cylinder seen from a little above: shoulders out from an oval lid,
        // straight sides, and a rounded base. The roundness says "can".
        var body = Path()
        body.move(to: CGPoint(x: 33, y: 18))
        body.addQuadCurve(to: CGPoint(x: 29, y: 28), control: CGPoint(x: 29, y: 20))
        body.addLine(to: CGPoint(x: 29, y: 80))
        body.addQuadCurve(to: CGPoint(x: 33, y: 86), control: CGPoint(x: 29, y: 84))
        body.addQuadCurve(to: CGPoint(x: 67, y: 86), control: CGPoint(x: 50, y: 93))
        body.addQuadCurve(to: CGPoint(x: 71, y: 80), control: CGPoint(x: 71, y: 84))
        body.addLine(to: CGPoint(x: 71, y: 28))
        body.addQuadCurve(to: CGPoint(x: 67, y: 18), control: CGPoint(x: 71, y: 20))
        body.closeSubpath()

        // A wavy stripe around the can, its label
        var stripe = Path()
        stripe.move(to: CGPoint(x: 26, y: 63))
        stripe.addCurve(to: CGPoint(x: 74, y: 60), control1: CGPoint(x: 40, y: 54), control2: CGPoint(x: 58, y: 72))
        stripe.addLine(to: CGPoint(x: 74, y: 71))
        stripe.addCurve(to: CGPoint(x: 26, y: 74), control1: CGPoint(x: 58, y: 83), control2: CGPoint(x: 40, y: 65))
        stripe.closeSubpath()

        context.fill(body, with: .color(Self.can))
        context.drawLayer { layer in
            layer.clip(to: body)
            // Shade down the right side
            layer.fill(Path(CGRect(x: 63, y: 14, width: 12, height: 80)), with: .color(Self.canShade))
            layer.fill(stripe, with: .color(Self.bolt))
            layer.stroke(stripe, with: .color(ink), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            // A shine down the left
            layer.fill(Path(roundedRect: CGRect(x: 33, y: 31, width: 3.2, height: 46), cornerRadius: 1.6),
                       with: .color(.white.opacity(0.6)))
            // The base below its ridge, in metal
            var base = Path()
            base.move(to: CGPoint(x: 26, y: 80))
            base.addQuadCurve(to: CGPoint(x: 74, y: 80), control: CGPoint(x: 50, y: 88))
            base.addLine(to: CGPoint(x: 74, y: 95))
            base.addLine(to: CGPoint(x: 26, y: 95))
            base.closeSubpath()
            layer.fill(base, with: .color(Self.metalShade))
        }
        // Ridges: the neck under the lid, and above the base
        var ridges = Path()
        ridges.move(to: CGPoint(x: 29.6, y: 27))
        ridges.addQuadCurve(to: CGPoint(x: 70.4, y: 27), control: CGPoint(x: 50, y: 35))
        ridges.move(to: CGPoint(x: 29, y: 80))
        ridges.addQuadCurve(to: CGPoint(x: 71, y: 80), control: CGPoint(x: 50, y: 88))
        context.stroke(ridges, with: .color(ink), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        context.stroke(body, with: .color(ink), style: outline)

        // The lid, an oval seen from above
        let lid = Path(ellipseIn: CGRect(x: 33, y: 13, width: 34, height: 10))
        context.fill(lid, with: .color(Self.metal))
        context.stroke(lid, with: .color(ink), lineWidth: 2.2)
        let rim = Path(ellipseIn: CGRect(x: 36.5, y: 15, width: 27, height: 6))
        context.stroke(rim, with: .color(Self.metalShade), lineWidth: 1.2)
        if open {
            // The opening, and the ring pull standing up behind it
            let hole = Path(ellipseIn: CGRect(x: 47, y: 15.2, width: 9.5, height: 4.4))
            context.fill(hole, with: .color(ink))
            var tab = context
            tab.translateBy(x: 45, y: 18.5)
            tab.rotate(by: .degrees(-58))
            let ring = Path(roundedRect: CGRect(x: -2, y: -3, width: 12, height: 6), cornerRadius: 3)
            tab.fill(ring, with: .color(Self.metal))
            tab.stroke(ring, with: .color(ink), lineWidth: 1.8)
            tab.fill(Path(ellipseIn: CGRect(x: 4.5, y: -1.3, width: 3.6, height: 2.6)), with: .color(ink))
        } else {
            // The ring pull lying flat, still sealed
            let ring = Path(roundedRect: CGRect(x: 44, y: 15.5, width: 12, height: 5), cornerRadius: 2.5)
            context.fill(ring, with: .color(Self.metal))
            context.stroke(ring, with: .color(ink), lineWidth: 1.6)
            context.fill(Path(ellipseIn: CGRect(x: 51, y: 16.8, width: 3.4, height: 2.4)), with: .color(ink))
        }

        // Face
        for x in [37.5, 52.5] {
            switch mood {
            case .awake:
                let eye = Path(ellipseIn: CGRect(x: x, y: 34, width: 10, height: 12.5))
                context.fill(eye, with: .color(.white))
                context.stroke(eye, with: .color(ink), lineWidth: 2)
                context.fill(Path(ellipseIn: CGRect(x: x + 3, y: 37.5, width: 5.6, height: 7.4)), with: .color(ink))
                context.fill(Path(ellipseIn: CGRect(x: x + 4, y: 38.4, width: 2.2, height: 2.2)), with: .color(.white))
            case .sleepy:
                var lid = Path()
                lid.move(to: CGPoint(x: x + 0.5, y: 41))
                lid.addQuadCurve(to: CGPoint(x: x + 9.5, y: 41), control: CGPoint(x: x + 5, y: 45.5))
                context.stroke(lid, with: .color(ink), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
        }
        for x in [33.5, 59.5] {
            context.fill(Path(ellipseIn: CGRect(x: x, y: 48, width: 7, height: 3.8)), with: .color(Self.blush))
        }
        var mouth = Path()
        switch mood {
        case .awake:
            mouth.move(to: CGPoint(x: 44, y: 50))
            mouth.addQuadCurve(to: CGPoint(x: 56, y: 50), control: CGPoint(x: 50, y: 58))
            mouth.closeSubpath()
            context.fill(mouth, with: .color(ink))
            context.stroke(mouth, with: .color(ink), style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
            // A bit of tongue
            context.fill(Path(ellipseIn: CGRect(x: 47.6, y: 52.6, width: 4.8, height: 2.6)), with: .color(Self.bolt))
        case .sleepy:
            mouth.move(to: CGPoint(x: 46.5, y: 52))
            mouth.addQuadCurve(to: CGPoint(x: 53.5, y: 52), control: CGPoint(x: 50, y: 54.5))
            context.stroke(mouth, with: .color(ink), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            if snores {
                for (x, y, s) in [(73.0, 22.0, 7.0), (80.0, 13.0, 5.0)] {
                    var z = Path()
                    z.move(to: CGPoint(x: x, y: y))
                    z.addLine(to: CGPoint(x: x + s, y: y))
                    z.addLine(to: CGPoint(x: x, y: y + s))
                    z.addLine(to: CGPoint(x: x + s, y: y + s))
                    context.stroke(z, with: .color(ink.opacity(0.75)),
                                   style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }
            }
        }
    }
}

/// The can fizzing while the Mac is kept awake
struct FizzingMascot: View {
    var awake: Bool
    var size: CGFloat = PanelMetrics.mascot
    var disc: Color? = AppColors.butter

    var body: some View {
        if awake {
            TimelineView(.animation(minimumInterval: 1 / 20)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                Mascot(mood: .awake, size: size, disc: disc, fizz: (t / 2.2).truncatingRemainder(dividingBy: 1))
            }
        } else {
            Mascot(mood: .sleepy, size: size, disc: disc)
        }
    }
}
