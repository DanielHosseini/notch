import AppKit

// The menu bar glyph: Nib's marshmallow head with two little ox horns, face punched out of it.
// 22×16 pt, y down, drawn as vectors so it's sharp at any scale. The face follows the mood:
// idle (round eyes, smile), busy (eyes glancing to the side), alert (wide eyes, "o" mouth,
// coral badge), happy (^ ^, something finished unseen).
enum MenuIcon {
    // `badge`: a dot in the corner for a finished turn you haven't opened (template, so it follows the menu bar).
    static func image(_ face: Mood, badge: Bool = false) -> NSImage {
        let img = NSImage(size: .init(width: 22, height: 16), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            // Template images can't carry color, so the waiting glyph is drawn in the menu bar's own
            // text color (resolved per draw, so it follows light/dark) with a coral badge.
            let ink: NSColor = face == .alert
                ? (NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black)
                : .black
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            ink.setFill(); ink.setStroke()
            for dir in [-1.0, 1.0] { let h = horn(dir); h.fill(); h.stroke() } // the stroke blunts the tip
            ctx.setBlendMode(.destinationOut) // a hairline gap, so the horns read as horns, not ears
            stroked(head(), 1.6).fill()
            ctx.setBlendMode(.normal)
            head().fill()
            ctx.setBlendMode(.destinationOut)
            features(face).fill()
            if face == .alert || badge { NSBezierPath(ovalIn: .init(x: 15, y: 9.8, width: 7, height: 7)).fill() } // gap around the badge
            ctx.setBlendMode(.normal)
            if badge { NSBezierPath(ovalIn: .init(x: 16, y: 10.8, width: 5, height: 5)).fill() }
            if face == .alert {
                NSColor(coral).setFill()
                NSBezierPath(ovalIn: .init(x: 16, y: 10.8, width: 5, height: 5)).fill()
            }
            ctx.endTransparencyLayer()
            return true
        }
        img.isTemplate = face != .alert
        img.cacheMode = .never // redraw on appearance changes (the waiting glyph picks its own color)
        img.accessibilityDescription = switch face {
        case .idle: "Notch"
        case .busy: "Notch: agents working"
        case .alert: "Notch: an agent needs you"
        case .happy: "Notch: agent finished"
        }
        return img
    }

    // A marshmallow: domed top, a little wider at the bottom, soft corners.
    static func head() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: .init(x: 11, y: 4.6))
        p.curve(to: .init(x: 17.6, y: 11.4), controlPoint1: .init(x: 15.6, y: 4.6), controlPoint2: .init(x: 17.6, y: 7.4))
        p.curve(to: .init(x: 13.8, y: 15.6), controlPoint1: .init(x: 17.6, y: 14.4), controlPoint2: .init(x: 16.4, y: 15.6))
        p.line(to: .init(x: 8.2, y: 15.6))
        p.curve(to: .init(x: 4.4, y: 11.4), controlPoint1: .init(x: 5.6, y: 15.6), controlPoint2: .init(x: 4.4, y: 14.4))
        p.curve(to: .init(x: 11, y: 4.6), controlPoint1: .init(x: 4.4, y: 7.4), controlPoint2: .init(x: 6.4, y: 4.6))
        p.close()
        return p
    }

    // A small horn bulging out and curling its tip back in, like an ox's (straight triangles
    // read as cat ears at this size; ears never curl inward). `dir` -1 is the left one.
    static func horn(_ dir: CGFloat) -> NSBezierPath {
        func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint { .init(x: 11 + dir * x, y: y) }
        let h = NSBezierPath()
        h.move(to: pt(2.4, 5.4))                                                            // inner base
        h.curve(to: pt(5.0, 0.9), controlPoint1: pt(3.4, 3.4), controlPoint2: pt(5.2, 2.8)) // inner edge up to the tip
        h.curve(to: pt(4.8, 6.2), controlPoint1: pt(7.6, 1.6), controlPoint2: pt(7.2, 5.2)) // outer edge bulges out, so the tip curls in
        h.close()
        h.lineWidth = 1.0; h.lineJoinStyle = .round
        return h
    }

    private static func stroked(_ p: NSBezierPath, _ width: CGFloat) -> NSBezierPath {
        NSBezierPath(cgPath: p.cgPath.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4))
    }

    private static func features(_ face: Mood) -> NSBezierPath {
        let f = NSBezierPath()
        let ey: CGFloat = 10.2
        for x in [8.3, 13.7] as [CGFloat] {
            switch face {
            case .idle: f.append(NSBezierPath(ovalIn: .init(x: x - 1.35, y: ey - 1.8, width: 2.7, height: 3.6)))
            case .alert: f.append(NSBezierPath(ovalIn: .init(x: x - 1.5, y: ey - 1.8, width: 3.0, height: 3.5)))
            case .busy: // round eyes glancing to the side, busy
                f.append(NSBezierPath(ovalIn: .init(x: x - 0.75, y: ey - 1.6, width: 2.5, height: 3.2)))
            case .happy:
                let a = NSBezierPath()
                a.move(to: .init(x: x - 1.5, y: ey + 0.9))
                a.curve(to: .init(x: x + 1.5, y: ey + 0.9), controlPoint1: .init(x: x - 1.0, y: ey - 1.6), controlPoint2: .init(x: x + 1.0, y: ey - 1.6))
                f.append(stroked(a, 1.1))
            }
        }
        switch face {
        case .alert: f.append(NSBezierPath(ovalIn: .init(x: 10.1, y: 12.7, width: 1.8, height: 1.6)))
        case .idle, .happy:
            let m = NSBezierPath()
            m.move(to: .init(x: 10, y: 13))
            m.curve(to: .init(x: 12, y: 13), controlPoint1: .init(x: 10.4, y: 14.1), controlPoint2: .init(x: 11.6, y: 14.1))
            f.append(stroked(m, 0.9))
        case .busy:
            let m = NSBezierPath()
            m.move(to: .init(x: 10.7, y: 13.3)); m.line(to: .init(x: 12.3, y: 13.3))
            f.append(stroked(m, 0.9))
        }
        return f
    }
}
