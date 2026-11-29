import SwiftUI

// Token history: a smooth hourly sparkline for today and the last 7 days, a GitHub-style
// heatmap for 30 days, then the top projects.
struct TokensView: View {
    @ObservedObject var tokens: Tokens
    @State private var range = Int(ProcessInfo.processInfo.environment["NOTCH_RANGE"] ?? "") ?? 1 // NOTCH_RANGE: dev

    var body: some View {
        let w = tokens.window(range)
        let total = w.days.reduce(0) { $0 + $1.1 }
        let output = w.projects.reduce(0) { $0 + $1.1.output }
        let top = w.projects.prefix(5)
        let biggest = max(top.first?.1.total ?? 1, 1)

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                ForEach([(1, "Today"), (7, "7 days"), (30, "30 days")], id: \.0) { r in
                    Button(r.1) { withAnimation(spring) { range = r.0 } }.buttonStyle(Pill(primary: range == r.0))
                }
                Spacer()
                if tokens.scanning { ProgressView().controlSize(.mini) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(compact(total)).font(.system(size: 26, weight: .semibold, design: .rounded))
                    .contentTransition(.numericText())
                Text("tokens").foregroundStyle(.white.opacity(0.5))
                Spacer()
                Text("\(compact(output)) output").foregroundStyle(.white.opacity(0.4))
            }
            .font(.system(size: 11, design: .rounded))
            .monospacedDigit()

            if range == 30 {
                Heatmap(days: w.days)
            } else {
                Sparkline(values: tokens.hourly(range), labels: range == 1 ? ["00", "06", "12", "18", "now"] : weekdayLabels())
                    .id(range) // redraw (and replay the draw-in) when the range changes
            }

            VStack(spacing: 6) {
                ForEach(Array(top), id: \.0) { p in
                    HStack(spacing: 8) {
                        Text(p.0).lineLimit(1).frame(width: 120, alignment: .leading)
                        GeometryReader { g in
                            Capsule().fill(Color.white.opacity(0.7))
                                .frame(width: max(3, g.size.width * CGFloat(p.1.total) / CGFloat(biggest)), height: 4)
                                .frame(maxHeight: .infinity, alignment: .center)
                        }
                        Text(compact(p.1.total)).foregroundStyle(.white.opacity(0.6)).frame(width: 48, alignment: .trailing)
                            .fontDesign(.rounded)
                    }
                    .frame(height: 16)
                }
                if top.isEmpty && !tokens.scanning {
                    Text("No usage in this window").foregroundStyle(.white.opacity(0.4)).frame(maxWidth: .infinity)
                }
            }
            .font(.system(size: 11))
            .monospacedDigit()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    static let weekday: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEE"); return f }()

    func weekdayLabels() -> [String] {
        // Calendar days, not 86400 s: right after midnight following a DST switch that lands a day off.
        (0..<7).reversed().map { Self.weekday.string(from: Calendar.current.date(byAdding: .day, value: -$0, to: Date())!) }
    }
}

// Smooth area chart that draws itself in from left to right.
struct Sparkline: View {
    let values: [Int]
    let labels: [String]
    @State private var drawn: CGFloat = 0

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { g in
                let pts = points(in: g.size)
                ZStack {
                    area(pts, height: g.size.height)
                        .fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                        .mask(alignment: .leading) { Rectangle().frame(width: g.size.width * drawn) }
                    line(pts).trim(from: 0, to: drawn)
                        .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    if let last = pts.last, drawn >= 1 {
                        Circle().fill(.white).frame(width: 5, height: 5).position(last)
                            .shadow(color: .white.opacity(0.8), radius: 4)
                    }
                }
            }
            .frame(height: 52)
            HStack {
                ForEach(labels.indices, id: \.self) { i in
                    Text(labels[i])
                    if i < labels.count - 1 { Spacer() }
                }
            }
            .font(.system(size: 9.5, design: .rounded))
            .foregroundStyle(.white.opacity(0.35))
        }
        .onAppear { withAnimation(.easeOut(duration: 0.9)) { drawn = 1 } }
    }

    func points(in size: CGSize) -> [CGPoint] {
        // Between 00:00 and 01:00 "Today" has a single hour: draw it flat across instead of nothing.
        let values = values.count == 1 ? values + values : values
        guard values.count > 1 else { return [] }
        let peak = CGFloat(max(values.max() ?? 1, 1))
        return values.enumerated().map { i, v in
            CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1),
                    y: size.height - 3 - (size.height - 6) * CGFloat(v) / peak)
        }
    }

    // Curve through the midpoints, so it's smooth without overshooting below zero.
    func line(_ p: [CGPoint]) -> Path {
        var path = Path()
        guard let first = p.first else { return path }
        path.move(to: first)
        for i in 1..<p.count {
            let mid = CGPoint(x: (p[i - 1].x + p[i].x) / 2, y: (p[i - 1].y + p[i].y) / 2)
            path.addQuadCurve(to: mid, control: p[i - 1])
        }
        path.addLine(to: p[p.count - 1])
        return path
    }

    func area(_ p: [CGPoint], height: CGFloat) -> Path {
        var path = line(p)
        guard let first = p.first, let last = p.last else { return path }
        path.addLine(to: CGPoint(x: last.x, y: height))
        path.addLine(to: CGPoint(x: first.x, y: height))
        path.closeSubpath()
        return path
    }
}

// One square per day, laid out like a calendar (Monday first), brighter = more tokens.
struct Heatmap: View {
    let days: [(String, Int)]
    @State private var shown = false
    static let day: DateFormatter = { let f = DateFormatter(); f.setLocalizedDateFormatFromTemplate("EEE d MMM"); return f }()

    var body: some View {
        let cal = Calendar(identifier: .iso8601)
        let dates = days.compactMap { d in Tokens.dayKey.date(from: d.0).map { ($0, d.1) } }
        let peak = Double(max(days.map(\.1).max() ?? 1, 1))
        // Pad the first week so each row starts on Monday.
        let lead = dates.first.map { (cal.component(.weekday, from: $0.0) + 5) % 7 } ?? 0
        let cells: [(Date, Int)?] = Array(repeating: nil, count: lead) + dates.map { Optional($0) }
        let weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
        let busiest = dates.max { $0.1 < $1.1 }
        let f = Self.day

        HStack(alignment: .top, spacing: 22) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, d in
                        Text(d).frame(width: 18)
                    }
                }
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.35))
                ForEach(weeks.indices, id: \.self) { w in
                    HStack(spacing: 4) {
                        ForEach(weeks[w].indices, id: \.self) { d in
                            if let cell = weeks[w][d] {
                                let v = Double(cell.1) / peak
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color.white.opacity(cell.1 == 0 ? 0.06 : 0.16 + 0.84 * pow(v, 0.6)))
                                    .frame(width: 18, height: 18)
                                    .overlay {
                                        if cal.isDateInToday(cell.0) {
                                            RoundedRectangle(cornerRadius: 4).stroke(Color.white, lineWidth: 1.2)
                                        }
                                    }
                                    .help("\(f.string(from: cell.0)): \(compact(cell.1))")
                                    .scaleEffect(shown ? 1 : 0.3)
                                    .opacity(shown ? 1 : 0)
                                    .animation(.spring(response: 0.35, dampingFraction: 0.7).delay(Double(w * 7 + d) * 0.008), value: shown)
                            } else {
                                Color.clear.frame(width: 18, height: 18)
                            }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                if let b = busiest, b.1 > 0 {
                    stat("Busiest day", f.string(from: b.0), compact(b.1))
                }
                let active = dates.filter { $0.1 > 0 }.count
                stat("Active days", "\(active) of \(dates.count)", nil)
                HStack(spacing: 3) {
                    Text("Less")
                    ForEach([0.06, 0.3, 0.55, 0.8, 1.0], id: \.self) { o in
                        RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(o)).frame(width: 9, height: 9)
                    }
                    Text("More")
                }
                .font(.system(size: 9.5, design: .rounded))
                .foregroundStyle(.white.opacity(0.4))
            }
        }
        .onAppear { shown = true }
    }

    func stat(_ label: String, _ value: String, _ extra: String?) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 10, design: .rounded)).foregroundStyle(.white.opacity(0.45))
            HStack(spacing: 6) {
                Text(value).font(.system(size: 12, weight: .semibold, design: .rounded))
                if let extra { Text(extra).font(.system(size: 11, design: .rounded)).foregroundStyle(.white.opacity(0.6)) }
            }
        }
    }
}
