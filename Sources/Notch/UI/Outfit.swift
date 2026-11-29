import Foundation
import SwiftUI

// What Nib wears: pyjamas and a nightcap at night, something for the weather when it's cold,
// raining or hot, otherwise a little something for the day of the week.
// Dev: NOTCH_OUTFIT=night|cold|rain|hot|mon|tue|wed|thu|fri|sat|sun forces one.
struct Outfit: Equatable {
    enum Hat { case nightcap, beanie, party, beret, crown, shades, flower }
    enum Neck { case scarf, bowtie, tie }
    var hat: Hat?
    var neck: Neck?
    var pyjamas = false
    var umbrella = false

    private static let forced = ProcessInfo.processInfo.environment["NOTCH_OUTFIT"]

    // Called every frame while Nib is on screen, so keep it cheap.
    static func now(_ date: Date, weather: Weather.Now?) -> Outfit {
        var key = forced
        let cal = Calendar.current
        let hour = cal.component(.hour, from: date)
        if key == nil, hour >= 22 || hour < 6 { key = "night" }
        if key == nil, let w = weather {
            if w.sky == .snow || w.celsius <= 3 { key = "cold" }
            else if w.sky == .rain { key = "rain" }
            else if w.sky == .sun && w.celsius >= 24 { key = "hot" }
        }
        let days = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        let today = days[cal.component(.weekday, from: date) - 1]
        switch key ?? today {
        case "night": return Outfit(hat: .nightcap, pyjamas: true)
        case "cold": return Outfit(hat: .beanie, neck: .scarf)
        case "rain": var o = weekday(today); o.umbrella = true; return o
        case "hot": return Outfit(hat: .shades)
        case let d: return weekday(d)
        }
    }

    private static func weekday(_ d: String) -> Outfit {
        switch d {
        case "mon": Outfit(neck: .bowtie)
        case "tue": Outfit(hat: .flower)
        case "wed": Outfit(hat: .beret)
        case "thu": Outfit(neck: .tie)
        case "fri": Outfit(hat: .party)
        case "sat": Outfit(hat: .shades)
        default: Outfit(hat: .crown) // Sunday
        }
    }

    // Horns poke out through knitted hats (drawn again on top of them).
    var hornsThroughHat: Bool { hat == .beanie || hat == .nightcap }

    // Drawn after the body and face, in Nib's 100×100 space (y down).
    func drawBody(_ c: GraphicsContext, body: Path) {
        guard pyjamas else { return }
        var p = c
        p.clip(to: body)
        let blue = Color(red: 0.62, green: 0.74, blue: 0.98)
        p.fill(Path(CGRect(x: 0, y: 72, width: 100, height: 30)), with: .color(blue))
        for x in stride(from: 16.0, through: 84, by: 9) {
            p.fill(Path(CGRect(x: x, y: 72, width: 3, height: 30)), with: .color(.white.opacity(0.55)))
        }
        p.fill(Path(roundedRect: CGRect(x: 14, y: 71, width: 72, height: 3.5), cornerRadius: 1.75), with: .color(Color(red: 0.42, green: 0.55, blue: 0.9)))
        for y in [79.0, 86.0] { p.fill(Path(ellipseIn: CGRect(x: 48.5, y: y, width: 3, height: 3)), with: .color(.white)) }
    }

    // Drawn before the body, so the body and hats sit in front.
    func drawBehind(_ c: GraphicsContext, t: Double) {
        if umbrella { // leaning on the left shoulder, the stick's end hidden behind the body
            let yellow = Color(red: 1.0, green: 0.8, blue: 0.25)
            var stick = Path()
            stick.move(to: CGPoint(x: 31, y: 10)); stick.addLine(to: CGPoint(x: 26, y: 66))
            c.stroke(stick, with: .color(Color(red: 0.45, green: 0.32, blue: 0.25)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            var u = c
            u.translateBy(x: 30, y: 13); u.rotate(by: .degrees(-16)); u.scaleBy(x: 0.9, y: 0.9)
            var canopy = Path()
            canopy.move(to: CGPoint(x: -27, y: 4))
            canopy.addQuadCurve(to: CGPoint(x: 27, y: 4), control: CGPoint(x: 0, y: -22))
            for i in 0..<4 { // scalloped hem, right to left
                let x0 = 27 - Double(i) * 13.5, x1 = x0 - 13.5
                canopy.addQuadCurve(to: CGPoint(x: x1, y: 4), control: CGPoint(x: (x0 + x1) / 2, y: 0))
            }
            u.fill(canopy, with: .color(yellow))
            u.fill(Path(ellipseIn: CGRect(x: -2, y: -12, width: 4, height: 4)), with: .color(yellow))
            guard t != 0 else { return } // the still pose: frozen drops read as specks
            for (i, x) in [-27.0, 27.0].enumerated() {
                let p = (t / 1.1 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                u.fill(Path(ellipseIn: CGRect(x: x - 1.2, y: 6 + p * 16, width: 2.4, height: 4)),
                       with: .color(Color(red: 0.55, green: 0.75, blue: 1).opacity(sin(p * .pi))))
            }
        }
    }

    func drawAccessories(_ c: GraphicsContext, t: Double) {
        switch neck {
        case .scarf:
            let red = Color(red: 0.86, green: 0.30, blue: 0.32)
            c.fill(Path(roundedRect: CGRect(x: 17, y: 72, width: 66, height: 9), cornerRadius: 4.5), with: .color(red))
            c.fill(Path(roundedRect: CGRect(x: 60, y: 76, width: 9, height: 19), cornerRadius: 3), with: .color(red))
            for y in [84.0, 89.0] { c.fill(Path(CGRect(x: 60, y: y, width: 9, height: 2)), with: .color(.white.opacity(0.8))) }
        case .bowtie:
            var b = Path()
            b.move(to: CGPoint(x: 50, y: 79)); b.addLine(to: CGPoint(x: 40, y: 74)); b.addLine(to: CGPoint(x: 40, y: 84)); b.closeSubpath()
            b.move(to: CGPoint(x: 50, y: 79)); b.addLine(to: CGPoint(x: 60, y: 74)); b.addLine(to: CGPoint(x: 60, y: 84)); b.closeSubpath()
            c.fill(b, with: .color(coral))
            c.fill(Path(roundedRect: CGRect(x: 47, y: 76, width: 6, height: 6), cornerRadius: 2), with: .color(Color(red: 0.85, green: 0.35, blue: 0.27)))
        case .tie:
            let navy = Color(red: 0.25, green: 0.35, blue: 0.7)
            var tie = Path()
            tie.move(to: CGPoint(x: 47.5, y: 81)); tie.addLine(to: CGPoint(x: 52.5, y: 81))
            tie.addLine(to: CGPoint(x: 55, y: 91)); tie.addLine(to: CGPoint(x: 50, y: 95)); tie.addLine(to: CGPoint(x: 45, y: 91)); tie.closeSubpath()
            c.fill(tie, with: .color(navy))
            c.fill(Path(roundedRect: CGRect(x: 46.5, y: 77, width: 7, height: 5), cornerRadius: 1.5), with: .color(navy))
        case nil: break
        }

        switch hat {
        case .nightcap:
            let navy = Color(red: 0.3, green: 0.38, blue: 0.78)
            var cap = Path()
            cap.move(to: CGPoint(x: 29, y: 25))
            cap.addCurve(to: CGPoint(x: 84, y: 30), control1: CGPoint(x: 34, y: -2), control2: CGPoint(x: 74, y: -4))
            cap.addCurve(to: CGPoint(x: 71, y: 25), control1: CGPoint(x: 78, y: 20), control2: CGPoint(x: 72, y: 18))
            cap.closeSubpath()
            c.fill(cap, with: .color(navy))
            for (x, y) in [(44.0, 12.0), (58.0, 8.0), (63.0, 17.0), (73.0, 14.0)] { // little stars
                c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 2.4, height: 2.4)), with: .color(Color(red: 1, green: 0.9, blue: 0.5)))
            }
            c.fill(Path(roundedRect: CGRect(x: 27, y: 21, width: 46, height: 8), cornerRadius: 4), with: .color(.white))
            c.fill(Path(ellipseIn: CGRect(x: 79.5, y: 25.5, width: 9, height: 9)), with: .color(.white))
        case .beanie:
            let red = Color(red: 0.86, green: 0.30, blue: 0.32)
            var dome = Path()
            dome.move(to: CGPoint(x: 28, y: 30))
            dome.addCurve(to: CGPoint(x: 72, y: 30), control1: CGPoint(x: 28, y: 8), control2: CGPoint(x: 72, y: 8))
            dome.closeSubpath()
            c.fill(dome, with: .color(red))
            c.fill(Path(roundedRect: CGRect(x: 26, y: 26, width: 48, height: 8), cornerRadius: 3), with: .color(Color(red: 0.72, green: 0.22, blue: 0.26)))
            for x in stride(from: 30.0, through: 70, by: 5) {
                c.fill(Path(CGRect(x: x, y: 27, width: 1.2, height: 6)), with: .color(.black.opacity(0.15)))
            }
            c.fill(Path(ellipseIn: CGRect(x: 44, y: 6, width: 12, height: 12)), with: .color(.white))
        case .party:
            var cone = Path()
            cone.move(to: CGPoint(x: 40, y: 25)); cone.addLine(to: CGPoint(x: 55, y: 2)); cone.addLine(to: CGPoint(x: 61, y: 25)); cone.closeSubpath()
            c.fill(cone, with: .color(coral))
            var stripes = c
            stripes.clip(to: cone)
            for y in [8.0, 16.0] {
                stripes.fill(Path(CGRect(x: 30, y: y, width: 40, height: 3.5)), with: .color(Color(red: 1, green: 0.85, blue: 0.35)))
            }
            c.fill(Path(ellipseIn: CGRect(x: 51.5, y: -1, width: 7, height: 7)), with: .color(Color(red: 1, green: 0.85, blue: 0.35)))
        case .beret:
            let wine = Color(red: 0.55, green: 0.2, blue: 0.32)
            var b = c
            b.translateBy(x: 52, y: 20); b.rotate(by: .degrees(-12))
            b.fill(Path(ellipseIn: CGRect(x: -22, y: -8, width: 44, height: 13)), with: .color(wine))
            b.fill(Path(roundedRect: CGRect(x: -1.5, y: -12, width: 3, height: 5), cornerRadius: 1.5), with: .color(wine))
        case .crown:
            let gold = Color(red: 1, green: 0.8, blue: 0.3)
            var cr = Path()
            cr.move(to: CGPoint(x: 39, y: 24)); cr.addLine(to: CGPoint(x: 38, y: 10)); cr.addLine(to: CGPoint(x: 44, y: 16))
            cr.addLine(to: CGPoint(x: 50, y: 7)); cr.addLine(to: CGPoint(x: 56, y: 16)); cr.addLine(to: CGPoint(x: 62, y: 10))
            cr.addLine(to: CGPoint(x: 61, y: 24)); cr.closeSubpath()
            c.fill(cr, with: .color(gold))
            c.fill(Path(ellipseIn: CGRect(x: 48, y: 17, width: 4, height: 4)), with: .color(coral))
        case .shades:
            let ink = Color(red: 0.2, green: 0.3, blue: 0.45) // tinted, not black: black reads as a frown at 22 pt
            for x in [34.0, 53.0] {
                c.fill(Path(roundedRect: CGRect(x: x, y: 25, width: 13, height: 8), cornerRadius: 3.5), with: .color(ink))
                c.fill(Path(roundedRect: CGRect(x: x + 2, y: 26.5, width: 4, height: 2), cornerRadius: 1), with: .color(.white.opacity(0.5)))
            }
            c.fill(Path(CGRect(x: 47, y: 27.5, width: 6, height: 1.5)), with: .color(ink))
        case .flower:
            let center = CGPoint(x: 29, y: 11) // on the left horn: the alert badge sits top right
            for i in 0..<5 {
                let a = Double(i) / 5 * 2 * .pi
                c.fill(Path(ellipseIn: CGRect(x: center.x + cos(a) * 4 - 3, y: center.y + sin(a) * 4 - 3, width: 6, height: 6)),
                       with: .color(Color(red: 1, green: 0.62, blue: 0.75)))
            }
            c.fill(Path(ellipseIn: CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5)), with: .color(Color(red: 1, green: 0.85, blue: 0.35)))
        case nil: break
        }
    }
}

// The local weather, from wttr.in (which places you by IP address; no location is sent).
// Fetched only while Nib is on screen, at most once an hour. Failures leave it nil.
final class Weather: ObservableObject {
    enum Sky { case sun, cloud, rain, snow }
    struct Now: Equatable { var celsius: Double; var sky: Sky }

    static let shared = Weather()
    @Published private(set) var now: Now?
    private var fetched = Date.distantPast

    #if DEBUG
    private init() { // self-check of the parser on replies wttr.in really sends
        assert(Self.parse("+-0°C|mmm") == Now(celsius: 0, sky: .cloud))
        assert(Self.parse("-4°C|**\n") == Now(celsius: -4, sky: .snow))
        assert(Self.parse("+12°C|/") == Now(celsius: 12, sky: .rain))
        assert(Self.parse("+26°C|o") == Now(celsius: 26, sky: .sun))
        assert(Self.parse("Unknown location") == nil)
    }
    #endif

    func refreshIfStale() {
        guard Date().timeIntervalSince(fetched) > 3600 else { return }
        fetched = Date()
        // %t temperature, %x condition symbol (o sun, m cloud, / rain, * snow, = fog); m = metric.
        guard let url = URL(string: "https://wttr.in/?format=%25t%7C%25x&m") else { return }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("curl", forHTTPHeaderField: "User-Agent") // plain-text reply
        URLSession.shared.dataTask(with: req) { data, _, _ in
            guard let s = data.flatMap({ String(data: $0, encoding: .utf8) }), let now = Self.parse(s) else { return }
            DispatchQueue.main.async { self.now = now }
        }.resume()
    }

    static func parse(_ s: String) -> Now? {
        let parts = s.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "|")
        guard parts.count == 2,
              // "+3°C", "-2°C", and at zero "+-0°C"
              let num = parts[0].range(of: #"-?\d+(\.\d+)?"#, options: .regularExpression),
              let c = Double(parts[0][num]) else { return nil }
        let x = parts[1]
        let sky: Sky = x.contains("*") ? .snow : x.contains("/") ? .rain : x == "o" ? .sun : .cloud
        return Now(celsius: c, sky: sky)
    }
}
