// Renders the 1024px app icon: graphite squircle, a notch hanging from the top edge,
// one coral "needs you" light, and a faint warm glow spilling from the notch.
// Usage: swift scripts/make-icon.swift out.png
import AppKit

let S: CGFloat = 1024
let img = NSImage(size: .init(width: S, height: S), flipped: true) { _ in
    let ctx = NSGraphicsContext.current!.cgContext
    // macOS icon grid: 824pt body, centered, ~22.5% corner radius.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)

    // Soft drop shadow under the body.
    ctx.saveGState()
    ctx.setShadow(offset: .init(width: 0, height: -14), blur: 36, color: NSColor(white: 0, alpha: 0.35).cgColor)
    NSColor(srgbRed: 0.09, green: 0.09, blue: 0.10, alpha: 1).setFill()
    squircle.fill()
    ctx.restoreGState()

    // Body: graphite, lighter at the top like a lit display.
    squircle.addClip()
    NSGradient(colors: [NSColor(srgbRed: 0.20, green: 0.20, blue: 0.22, alpha: 1),
                        NSColor(srgbRed: 0.075, green: 0.075, blue: 0.085, alpha: 1)])!
        .draw(in: body, angle: 90) // flipped view: 90 puts the first color at the top

    // Warm glow falling from the notch.
    let coral = NSColor(srgbRed: 1, green: 0.45, blue: 0.38, alpha: 1)
    NSGradient(colors: [coral.withAlphaComponent(0.28), coral.withAlphaComponent(0)])!
        .draw(fromCenter: .init(x: 512, y: 250), radius: 0, toCenter: .init(x: 512, y: 250), radius: 380, options: [])

    // The notch: a wide tab hanging from the top edge, with concave ears.
    let nw: CGFloat = 520, nh: CGFloat = 176, ear: CGFloat = 34, r: CGFloat = 88
    let x0 = 512 - nw / 2, x1 = 512 + nw / 2, top = body.minY
    let notch = NSBezierPath()
    notch.move(to: .init(x: x0 - ear, y: top))
    notch.curve(to: .init(x: x0, y: top + ear), controlPoint1: .init(x: x0 - ear / 3, y: top), controlPoint2: .init(x: x0, y: top + ear / 3))
    notch.line(to: .init(x: x0, y: top + nh - r))
    notch.curve(to: .init(x: x0 + r, y: top + nh), controlPoint1: .init(x: x0, y: top + nh - r * 0.45), controlPoint2: .init(x: x0 + r * 0.45, y: top + nh))
    notch.line(to: .init(x: x1 - r, y: top + nh))
    notch.curve(to: .init(x: x1, y: top + nh - r), controlPoint1: .init(x: x1 - r * 0.45, y: top + nh), controlPoint2: .init(x: x1, y: top + nh - r * 0.45))
    notch.line(to: .init(x: x1, y: top + ear))
    notch.curve(to: .init(x: x1 + ear, y: top), controlPoint1: .init(x: x1, y: top + ear / 3), controlPoint2: .init(x: x1 + ear / 3, y: top))
    notch.close()
    NSColor(srgbRed: 0.02, green: 0.02, blue: 0.025, alpha: 1).setFill()
    notch.fill()

    // Hairline along the notch's lower edge so it separates from the glow.
    NSColor(white: 1, alpha: 0.06).setStroke()
    notch.lineWidth = 2
    notch.stroke()

    // Status lights inside the notch: a dim "working" pip and the coral "needs you" light.
    let cy = top + nh * 0.56
    NSColor(white: 1, alpha: 0.22).setFill()
    NSBezierPath(ovalIn: CGRect(x: x0 + 92 - 17, y: cy - 17, width: 34, height: 34)).fill()
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 40, color: coral.withAlphaComponent(0.9).cgColor)
    coral.setFill()
    NSBezierPath(ovalIn: CGRect(x: x1 - 92 - 26, y: cy - 26, width: 52, height: 52)).fill()
    ctx.restoreGState()

    // Inner rim so the body edge reads on dark wallpapers.
    NSColor(white: 1, alpha: 0.09).setStroke()
    let rim = NSBezierPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), xRadius: 185, yRadius: 185)
    rim.lineWidth = 3
    rim.stroke()
    return true
}
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = img.size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
img.draw(in: CGRect(x: 0, y: 0, width: S, height: S))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
