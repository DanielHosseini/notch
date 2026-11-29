import AppKit
import SwiftUI

// Nib: a small marshmallow monster with two ridged horns and one fang who keeps watch over
// your agents. Drawn by hand in a Canvas (no images), redrawn on a TimelineView while
// visible, so it stays cheap and never stutters.
//
// Moods follow the agents: idle (breathes, blinks, watches your pointer), busy (bobs and
// scans side to side), alert (hops with a coral "!"), happy (eyes go ^ ^).
struct Mascot: View {
    var mood: Mood
    var size: CGFloat = 40
    var caffeinated = false // holding a steaming mug while something keeps the Mac awake
    @Environment(\.live) private var live
    @ObservedObject private var weather = Weather.shared

    // A still pose, redrawn when the mood changes and once a minute (for the outfit's clock).
    // For the closed notch, which must not animate in SwiftUI (see CLAUDE.md, "No idle work").
    var still = false

    var body: some View {
        GeometryReader { g in
            let frame = g.frame(in: .global)
            if still {
                TimelineView(.periodic(from: .now, by: 60)) { ctx in
                    canvas(ctx.date, t: 0, look: .zero)
                        .onChange(of: ctx.date) { Weather.shared.refreshIfStale() } // the closed Nib may never reappear
                }
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !live)) { ctx in
                    canvas(ctx.date, t: ctx.date.timeIntervalSinceReferenceDate, look: look(at: frame))
                }
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: mood)
        .onAppear { Weather.shared.refreshIfStale() }
    }

    // Hats, hops and the badge reach above Nib's box: the canvas has 15% headroom above it.
    static let headroom: CGFloat = 15

    private func canvas(_ date: Date, t: Double, look: CGVector) -> some View {
        Canvas { c, sz in
            var c = c
            c.translateBy(x: 0, y: Self.headroom * sz.width / 100)
            draw(c, scale: sz.width / 100, t: t, look: look, outfit: Outfit.now(date, weather: weather.now))
        } symbols: {
            // Laid out once, not on every frame (drawing the Text directly cost ~1.5% CPU).
            Text("!").font(.system(size: 13, weight: .black, design: .rounded)).foregroundColor(.white).tag(0)
            Text("z").font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundColor(Color(red: 0.75, green: 0.82, blue: 1)).tag(1)
        }
        .frame(width: size, height: size * (1 + Self.headroom / 100))
        .offset(y: -size * Self.headroom / 100)
    }

    // Unit vector-ish (length ≤ 1) from the mascot toward the pointer, in view coordinates (y down).
    private func look(at f: CGRect) -> CGVector {
        guard let w = NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible }) else { return .zero }
        let m = NSEvent.mouseLocation
        let dx = m.x - (w.frame.minX + f.midX)
        let dy = (w.frame.maxY - f.midY) - m.y
        let d = max(1, hypot(dx, dy)), k = min(1, d / 140)
        return CGVector(dx: dx / d * k, dy: dy / d * k)
    }

    private static let body = Color(red: 0.97, green: 0.95, blue: 0.92)
    private static let shade = Color(red: 0.86, green: 0.83, blue: 0.80)
    private static let horn = Color(red: 0.80, green: 0.76, blue: 0.88) // lavender, ridged: reads as horn, not ear
    private static let ink = Color(red: 0.10, green: 0.09, blue: 0.11)
    private static let blush = Color(red: 1.0, green: 0.55, blue: 0.60)

    private func draw(_ c: GraphicsContext, scale s: CGFloat, t: Double, look: CGVector, outfit: Outfit) {
        var c = c
        c.scaleBy(x: s, y: s)

        // Motion: breathing always; busy bobs; alert hops every 1.6 s.
        let breathe = sin(t * 2 * .pi * 0.35) * 0.025
        var lift = 0.0
        switch mood {
        case .busy: lift = -abs(sin(t * 2 * .pi * 1.4)) * 3
        case .alert:
            let p = t.truncatingRemainder(dividingBy: 1.6) / 1.6
            lift = p < 0.22 ? -sin(p / 0.22 * .pi) * 7 : 0
        default: break
        }
        c.translateBy(x: 0, y: lift)
        // Squash and stretch around the feet.
        c.translateBy(x: 50, y: 92)
        c.scaleBy(x: 1 - breathe, y: 1 + breathe)
        c.translateBy(x: -50, y: -92)

        // Soft shadow on the ground (stays put while the body hops).
        var ground = c
        ground.translateBy(x: 0, y: -lift)
        ground.fill(Path(ellipseIn: CGRect(x: 26, y: 91, width: 48, height: 6)), with: .color(.black.opacity(0.35)))

        // Horns: short, curving up and out, soft tips (straight triangles at the corners read as cat ears).
        var horns = Path()
        for dir in [-1.0, 1.0] {
            func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: 50 + dir * x, y: y) }
            horns.move(to: pt(8, 23))                                                   // inner base
            horns.addCurve(to: pt(21, 9), control1: pt(10, 15), control2: pt(16, 10))   // inner edge up to the tip
            horns.addCurve(to: pt(20, 27), control1: pt(24, 10), control2: pt(21, 19))  // outer edge back down
            horns.closeSubpath()
        }
        horns = horns.strokedPath(StrokeStyle(lineWidth: 3, lineJoin: .round)).union(horns)
        var ridges = Path()
        for dir in [-1.0, 1.0] {
            for (y, w) in [(14.0, 3.6), (19.0, 4.4)] {
                let x = 50 + dir * (17 - (y - 14) * 0.2)
                ridges.move(to: CGPoint(x: x - w, y: y + 1.2))
                ridges.addQuadCurve(to: CGPoint(x: x + w, y: y + 1.2), control: CGPoint(x: x, y: y - 1))
            }
        }
        func drawHorns(_ c: GraphicsContext) {
            c.fill(horns, with: .color(Self.horn))
            var r = c
            r.clip(to: horns)
            r.stroke(ridges, with: .color(Self.ink.opacity(0.22)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        }
        outfit.drawBehind(c, t: t)
        drawHorns(c)

        // Body: a squishy rounded blob, slightly wider at the bottom, lit from above.
        var b = Path()
        b.move(to: CGPoint(x: 50, y: 20))
        b.addCurve(to: CGPoint(x: 86, y: 62), control1: CGPoint(x: 76, y: 20), control2: CGPoint(x: 86, y: 38))
        b.addCurve(to: CGPoint(x: 72, y: 92), control1: CGPoint(x: 86, y: 80), control2: CGPoint(x: 82, y: 92))
        b.addLine(to: CGPoint(x: 28, y: 92))
        b.addCurve(to: CGPoint(x: 14, y: 62), control1: CGPoint(x: 18, y: 92), control2: CGPoint(x: 14, y: 80))
        b.addCurve(to: CGPoint(x: 50, y: 20), control1: CGPoint(x: 14, y: 38), control2: CGPoint(x: 24, y: 20))
        c.fill(b, with: .linearGradient(Gradient(colors: [Self.body, Self.shade]),
                                         startPoint: CGPoint(x: 50, y: 22), endPoint: CGPoint(x: 50, y: 94)))
        outfit.drawBody(c, body: b)
        // Feet.
        for x in [34.0, 66.0] {
            c.fill(Path(ellipseIn: CGRect(x: x - 8, y: 86, width: 16, height: 8)), with: .color(Self.shade))
        }

        // Cheeks.
        for x in [27.0, 73.0] {
            c.fill(Path(ellipseIn: CGRect(x: x - 6, y: 61, width: 12, height: 6)), with: .color(Self.blush.opacity(0.45)))
        }

        // Eyes: follow the pointer; busy scans side to side; blink every ~3.7 s.
        var gaze = look
        if mood == .busy { gaze = CGVector(dx: sin(t * 2.4) * 0.9, dy: 0.5) }
        let blinkPhase = t.truncatingRemainder(dividingBy: 3.7)
        let open = blinkPhase < 0.13 ? max(0.08, abs(blinkPhase - 0.065) / 0.065) : 1
        let ex = gaze.dx * 4, ey = gaze.dy * 3
        for x in [39.0, 61.0] {
            if mood == .happy {
                var arc = Path()
                arc.move(to: CGPoint(x: x - 6, y: 52))
                arc.addQuadCurve(to: CGPoint(x: x + 6, y: 52), control: CGPoint(x: x, y: 42))
                c.stroke(arc, with: .color(Self.ink), style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
            } else {
                let h = 15 * open, w = mood == .alert ? 12.5 : 11.0
                let r = CGRect(x: x - w / 2 + ex, y: 50 - h / 2 + ey, width: w, height: h)
                c.fill(Path(ellipseIn: r), with: .color(Self.ink))
                if open > 0.5 { // catchlights
                    c.fill(Path(ellipseIn: CGRect(x: r.midX + 0.5, y: r.minY + 2.5, width: 4, height: 4)), with: .color(.white))
                    c.fill(Path(ellipseIn: CGRect(x: r.midX - 3, y: r.maxY - 5, width: 2, height: 2)), with: .color(.white.opacity(0.7)))
                }
            }
        }

        // Mouth.
        let mx = 50 + ex * 0.4, my = 67.0
        switch mood {
        case .alert:
            c.fill(Path(ellipseIn: CGRect(x: mx - 4, y: my - 3, width: 8, height: 9)), with: .color(Self.ink))
        case .happy:
            var m = Path()
            m.move(to: CGPoint(x: mx - 8, y: my - 2))
            m.addQuadCurve(to: CGPoint(x: mx + 8, y: my - 2), control: CGPoint(x: mx, y: my + 10))
            m.closeSubpath()
            c.fill(m, with: .color(Self.ink))
            c.fill(Path(ellipseIn: CGRect(x: mx - 4, y: my + 1, width: 8, height: 4)), with: .color(Self.blush))
        case .busy:
            var m = Path()
            m.move(to: CGPoint(x: mx - 6, y: my))
            m.addQuadCurve(to: CGPoint(x: mx, y: my), control: CGPoint(x: mx - 3, y: my + 2.5))
            m.addQuadCurve(to: CGPoint(x: mx + 6, y: my), control: CGPoint(x: mx + 3, y: my - 2.5))
            c.stroke(m, with: .color(Self.ink), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        case .idle:
            var m = Path()
            m.move(to: CGPoint(x: mx - 7, y: my - 1))
            m.addQuadCurve(to: CGPoint(x: mx + 7, y: my - 1), control: CGPoint(x: mx, y: my + 6))
            c.stroke(m, with: .color(Self.ink), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        // The fang.
        if mood != .alert {
            var f = Path()
            f.move(to: CGPoint(x: mx + 1.5, y: my + 1.2))
            f.addLine(to: CGPoint(x: mx + 5.5, y: my + 0.6))
            f.addLine(to: CGPoint(x: mx + 3.8, y: my + 5.5))
            f.closeSubpath()
            c.fill(f, with: .color(.white))
            c.stroke(f, with: .color(Self.ink.opacity(0.6)), lineWidth: 0.8)
        }

        // Clothes, then horns poking out through a knitted hat.
        outfit.drawAccessories(c, t: t)
        if outfit.hornsThroughHat {
            var top = c
            top.clip(to: Path(CGRect(x: 0, y: -Self.headroom, width: 100, height: 19 + Self.headroom)))
            drawHorns(top)
        }

        // The mug, held at Nib's side, steam curling up out of it.
        if caffeinated {
            let mug = CGRect(x: 76, y: 60, width: 21, height: 22)
            var handle = Path()
            handle.addEllipse(in: CGRect(x: 91, y: 64, width: 11, height: 11))
            c.stroke(handle, with: .color(Color(red: 0.55, green: 0.36, blue: 0.27)), lineWidth: 3)
            c.fill(Path(roundedRect: mug, cornerRadius: 4.5), with: .color(Color(red: 0.55, green: 0.36, blue: 0.27)))
            c.fill(Path(roundedRect: CGRect(x: mug.minX + 1.5, y: mug.minY + 1.5, width: mug.width - 3, height: 4.5), cornerRadius: 2),
                   with: .color(Color(red: 0.32, green: 0.2, blue: 0.14)))
            for (i, x) in [82.0, 91.0].enumerated() {
                let p = (t / 1.8 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                var wisp = Path()
                let y0 = 57 - p * 12
                wisp.move(to: CGPoint(x: x, y: y0))
                wisp.addCurve(to: CGPoint(x: x, y: y0 - 12), control1: CGPoint(x: x - 4, y: y0 - 4), control2: CGPoint(x: x + 4, y: y0 - 8))
                c.stroke(wisp, with: .color(.white.opacity(0.75 * sin(p * .pi))), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
        }

        // Sleepy z's drifting up when nothing's going on at night.
        if !still, outfit.pyjamas, mood == .idle, let z = c.resolveSymbol(id: 1) {
            for i in 0..<2 {
                let p = (t / 2.6 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                var zc = c
                zc.opacity = sin(p * .pi) * 0.85
                zc.translateBy(x: 10 - p * 6, y: 42 - p * 26) // the cap's tail droops to the right
                zc.scaleBy(x: 0.6 + p * 0.5, y: 0.6 + p * 0.5)
                zc.draw(z, at: .zero)
            }
        }

        // Alert badge.
        if mood == .alert {
            let pop = 1 + max(0, sin(t * 2 * .pi / 1.6)) * 0.12
            let r = CGRect(x: 78 - 9 * pop, y: 10 - 9 * pop, width: 18 * pop, height: 18 * pop)
            c.fill(Path(ellipseIn: r), with: .color(coral))
            if let bang = c.resolveSymbol(id: 0) { c.draw(bang, at: CGPoint(x: r.midX, y: r.midY)) }
        }
    }
}
