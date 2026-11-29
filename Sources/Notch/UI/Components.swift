import SwiftUI

// MARK: - UI

let coral = Color(red: 1, green: 0.45, blue: 0.38)
let amber = Color(red: 1.0, green: 0.78, blue: 0.4) // warnings that aren't a request: "runs outside the sandbox"
let spring = Animation.spring(response: 0.36, dampingFraction: 0.8)

// Black notch silhouette: concave "ears" at the top corners, rounded bottom.
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: .init(x: r.minX, y: r.minY))
        p.addQuadCurve(to: .init(x: r.minX + top, y: r.minY + top), control: .init(x: r.minX + top, y: r.minY))
        p.addLine(to: .init(x: r.minX + top, y: r.maxY - bottom))
        p.addQuadCurve(to: .init(x: r.minX + top + bottom, y: r.maxY), control: .init(x: r.minX + top, y: r.maxY))
        p.addLine(to: .init(x: r.maxX - top - bottom, y: r.maxY))
        p.addQuadCurve(to: .init(x: r.maxX - top, y: r.maxY - bottom), control: .init(x: r.maxX - top, y: r.maxY))
        p.addLine(to: .init(x: r.maxX - top, y: r.minY + top))
        p.addQuadCurve(to: .init(x: r.maxX, y: r.minY), control: .init(x: r.maxX - top, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct Pill: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Capsule().fill(primary ? Color.white : Color.white.opacity(0.12)))
            .foregroundStyle(primary ? Color.black : Color.white)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}

struct SizeKey: PreferenceKey {
    static var defaultValue = CGSize.zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

// Whether looping animations should run. The open panel stays laid out (invisible) while
// closed, and its spinners and pulses would otherwise animate forever for nobody.
struct LiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var live: Bool { get { self[LiveKey.self] } set { self[LiveKey.self] = newValue } }
}

struct LimitView: View {
    let name: String
    let l: Limit
    var body: some View {
        HStack(spacing: 6) {
            Text(name).foregroundStyle(.white.opacity(0.5))
            Capsule().fill(Color.white.opacity(0.12)).frame(width: 48, height: 4)
                .overlay(alignment: .leading) {
                    Capsule().fill(l.pct >= 90 ? coral : .white).frame(width: 48 * min(l.pct, 100) / 100, height: 4)
                }
            Text("\(Int(l.pct))%")
            if let r = l.resets {
                Text(r.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
        .font(.system(size: 10, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
    }
}
