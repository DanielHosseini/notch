import AppKit
import SwiftUI

// Looping animations that run in the closed notch for as long as agents work or wait.
// SwiftUI's repeating animations are recomputed by the app every frame (a spinner alone cost
// ~4% CPU); these are Core Animation layers, which the render server animates on its own,
// so the app's CPU stays near zero. Each honours the `live` environment value.

private final class LayerView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil } // purely decorative
    // AppKit rescales only the view's own layer; text layers added by hand stay blurry on a
    // display with another scale unless told.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        func apply(_ l: CALayer) { if l is CATextLayer { l.contentsScale = scale }; l.sublayers?.forEach(apply) }
        layer?.sublayers?.forEach(apply)
    }
}

private func loop(_ keyPath: String, from: Any, to: Any, duration: Double, autoreverses: Bool = false,
                  timing: CAMediaTimingFunctionName = .linear) -> CABasicAnimation {
    let a = CABasicAnimation(keyPath: keyPath)
    a.fromValue = from
    a.toValue = to
    a.duration = duration
    a.autoreverses = autoreverses
    a.repeatCount = .infinity
    a.timingFunction = CAMediaTimingFunction(name: timing)
    a.isRemovedOnCompletion = false
    return a
}

// Green arc, 0.9 s per turn.
struct Spinner: NSViewRepresentable {
    var size: CGFloat = 9
    @Environment(\.live) private var live

    func makeNSView(context: Context) -> NSView {
        let v = LayerView(frame: CGRect(x: 0, y: 0, width: size, height: size))
        v.wantsLayer = true
        let arc = CAShapeLayer()
        arc.frame = v.bounds
        arc.path = CGPath(ellipseIn: v.bounds.insetBy(dx: 1, dy: 1), transform: nil)
        arc.strokeStart = 0.05
        arc.strokeEnd = 0.75
        arc.lineWidth = 1.7
        arc.lineCap = .round
        arc.fillColor = nil
        arc.strokeColor = NSColor.systemGreen.cgColor
        v.layer?.addSublayer(arc)
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        guard let arc = v.layer?.sublayers?.first else { return }
        if live, arc.animation(forKey: "spin") == nil {
            arc.add(loop("transform.rotation.z", from: 0, to: -2 * Double.pi, duration: 0.9), forKey: "spin")
        } else if !live {
            arc.removeAllAnimations()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

// Coral dot that breathes between full and 30% opacity until the request is answered.
struct PulseDot: NSViewRepresentable {
    var size: CGFloat = 6
    @Environment(\.live) private var live

    func makeNSView(context: Context) -> NSView {
        let v = LayerView(frame: CGRect(x: 0, y: 0, width: size, height: size))
        v.wantsLayer = true
        let dot = CALayer()
        dot.frame = v.bounds
        dot.cornerRadius = size / 2
        dot.backgroundColor = NSColor(coral).cgColor
        v.layer?.addSublayer(dot)
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        guard let dot = v.layer?.sublayers?.first else { return }
        if live, dot.animation(forKey: "pulse") == nil {
            dot.add(loop("opacity", from: 1.0, to: 0.3, duration: 0.8, autoreverses: true, timing: .easeInEaseOut), forKey: "pulse")
        } else if !live {
            dot.removeAllAnimations()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
}

// Coral light spilling down from the closed notch while an agent needs you. Never takes clicks.
struct NotchGlow: NSViewRepresentable {
    let width: CGFloat
    @Environment(\.live) private var live

    func makeNSView(context: Context) -> NSView {
        let v = LayerView(frame: CGRect(x: 0, y: 0, width: width * 1.25, height: 64))
        v.wantsLayer = true
        let g = CAGradientLayer()
        g.type = .radial
        g.frame = v.bounds
        g.colors = [NSColor(coral).withAlphaComponent(0.9).cgColor,
                    NSColor(coral).withAlphaComponent(0.22).cgColor,
                    NSColor(coral).withAlphaComponent(0).cgColor]
        g.locations = [0, 0.45, 1]
        g.startPoint = CGPoint(x: 0.5, y: 0)  // top center (flipped view)
        g.endPoint = CGPoint(x: 1, y: 1)
        v.layer?.addSublayer(g)
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        guard let g = v.layer?.sublayers?.first else { return }
        let size = CGSize(width: width * 1.25, height: 64)
        if g.frame.size != size { // the notch is wider on another display
            CATransaction.begin(); CATransaction.setDisableActions(true)
            g.frame = CGRect(origin: .zero, size: size)
            CATransaction.commit()
        }
        if live, g.animation(forKey: "breathe") == nil {
            g.add(loop("opacity", from: 0.5, to: 1.0, duration: 1.5, autoreverses: true, timing: .easeInEaseOut), forKey: "breathe")
        } else if !live {
            g.removeAllAnimations()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        CGSize(width: width * 1.25, height: 64)
    }
}

// Text that scrolls sideways inside a fixed-width slot (26 pt/s).
// Only scrolls when it doesn't fit; text that fits sits at the trailing edge, unfaded.
struct Marquee: NSViewRepresentable {
    let text: String
    var width: CGFloat = 82
    var color: NSColor = NSColor(coral)
    @Environment(\.live) private var live

    private var font: NSFont {
        let base = NSFont.systemFont(ofSize: 11, weight: .semibold)
        return NSFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 11) ?? base
    }

    func makeNSView(context: Context) -> NSView {
        let v = LayerView(frame: CGRect(x: 0, y: 0, width: width, height: 14))
        v.wantsLayer = true
        v.layer?.masksToBounds = true
        v.layer?.addSublayer(CALayer()) // the moving strip, filled in update
        return v
    }

    private func fade(_ bounds: CGRect) -> CALayer {
        let f = CAGradientLayer()
        f.frame = bounds
        f.startPoint = CGPoint(x: 0, y: 0.5)
        f.endPoint = CGPoint(x: 1, y: 0.5)
        f.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        f.locations = [0, 0.12, 0.88, 1]
        return f
    }

    func updateNSView(_ v: NSView, context: Context) {
        guard let strip = v.layer?.sublayers?.first else { return }
        let gap: CGFloat = 20
        let attr = NSAttributedString(string: text, attributes: [.font: font])
        let w = ceil(attr.size().width), scrolls = w > width
        if (strip.value(forKey: "text") as? String) != text {
            strip.setValue(text, forKey: "text")
            strip.sublayers?.forEach { $0.removeFromSuperlayer() }
            for i in 0..<(scrolls ? 2 : 1) {
                let t = CATextLayer()
                t.string = text
                t.font = font
                t.fontSize = 11
                t.foregroundColor = color.cgColor
                t.contentsScale = v.window?.backingScaleFactor ?? 2 // NSScreen.main may be a 1x external display
                t.frame = CGRect(x: CGFloat(i) * (w + gap), y: 0, width: w + 2, height: 14)
                strip.addSublayer(t)
            }
            // Text that fits sits at the trailing edge, unfaded; only scrolling text fades out.
            strip.frame = CGRect(x: scrolls ? 0 : max(0, width - w - 2), y: 0, width: scrolls ? 2 * (w + gap) : w + 2, height: 14)
            v.layer?.mask = scrolls ? fade(CGRect(x: 0, y: 0, width: width, height: 14)) : nil // not v.bounds: zero until SwiftUI lays it out, and a zero mask hides everything
            strip.removeAllAnimations()
        }
        if live, scrolls, strip.animation(forKey: "scroll") == nil {
            strip.add(loop("transform.translation.x", from: 0, to: -(w + gap), duration: Double(w + gap) / 26), forKey: "scroll")
        } else if !live || !scrolls {
            strip.removeAllAnimations()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        CGSize(width: width, height: 14)
    }
}

// A tiny mug with two wisps of steam, while Amphetamine (or a caffeinate you ran) keeps the
// Mac awake. Steam rises and fades, staggered, on Core Animation. The mug is centred in the box
// (so it lines up with Nib and the spinner); the steam rises above it, outside the box.
struct CoffeeCup: NSViewRepresentable {
    @Environment(\.live) private var live
    static let size = CGSize(width: 13, height: 15)

    func makeNSView(context: Context) -> NSView {
        let v = LayerView(frame: CGRect(origin: .zero, size: Self.size))
        v.wantsLayer = true
        let ink = NSColor.white.withAlphaComponent(0.88).cgColor
        let mug = CAShapeLayer()
        mug.path = CGPath(roundedRect: CGRect(x: 1, y: 3.75, width: 8, height: 7.5), cornerWidth: 1.8, cornerHeight: 1.8, transform: nil)
        mug.fillColor = ink
        let handle = CAShapeLayer()
        handle.path = CGPath(ellipseIn: CGRect(x: 7.2, y: 5.35, width: 4.2, height: 4.2), transform: nil)
        handle.fillColor = nil
        handle.strokeColor = ink
        handle.lineWidth = 1.3
        v.layer?.addSublayer(handle)
        v.layer?.addSublayer(mug)
        for x in [3.5, 6.5] {
            let wisp = CAShapeLayer()
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x, y: 2.75))
            p.addCurve(to: CGPoint(x: x, y: -2.75), control1: CGPoint(x: x - 1.6, y: 0.75), control2: CGPoint(x: x + 1.6, y: -0.75))
            wisp.path = p
            wisp.fillColor = nil
            wisp.strokeColor = NSColor.white.withAlphaComponent(0.7).cgColor
            wisp.lineWidth = 1
            wisp.lineCap = .round
            wisp.opacity = 0
            v.layer?.addSublayer(wisp)
        }
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        let wisps = (v.layer?.sublayers ?? []).suffix(2)
        for (i, w) in wisps.enumerated() {
            if live, w.animation(forKey: "steam") == nil {
                let rise = CABasicAnimation(keyPath: "transform.translation.y")
                rise.fromValue = 2; rise.toValue = -2
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = [0, 0.9, 0]; fade.keyTimes = [0, 0.35, 1]
                let g = CAAnimationGroup()
                g.animations = [rise, fade]
                g.duration = 1.8
                g.repeatCount = .infinity
                g.isRemovedOnCompletion = false
                g.beginTime = CACurrentMediaTime() + Double(i) * 0.9
                g.fillMode = .backwards
                w.add(g, forKey: "steam")
            } else if !live {
                w.removeAllAnimations()
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? { Self.size }
}
