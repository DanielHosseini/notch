import SwiftUI

struct Row: View {
    let s: Session
    let action: () -> Void
    var remove: (() -> Void)? = nil
    static let height: CGFloat = 44
    @State private var hover = false
    @Environment(\.live) private var live

    // Same text as `Text(date, style: .relative)` ("1 min, 7 sec"). That Text runs its own timer per
    // row, which kept ticking while the panel was closed and, open, forced extra frames out of step
    // with the mascot. This ticks on the animation frames already being drawn, and stops with `live`.
    static let age: DateComponentsFormatter = {
        let f = DateComponentsFormatter()
        f.unitsStyle = .short
        f.maximumUnitCount = 2
        f.allowedUnits = [.year, .month, .weekOfMonth, .day, .hour, .minute, .second]
        return f
    }()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                dot.frame(width: 12).background(ring).frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(s.project).font(.system(size: 12, weight: .semibold))
                        if let w = s.worktree {
                            Label(w, systemImage: "square.stack.3d.up").labelStyle(.titleAndIcon)
                                .foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                        }
                        if let b = s.branch { Text(b).foregroundStyle(.white.opacity(0.4)).lineLimit(1) }
                        if s.subagents > 0 {
                            Label(s.phase == .done ? "\(s.subagents) in background" : "\(s.subagents)", systemImage: "person.2.fill")
                                .foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Group {
                            if let c = s.ctx, c >= 80 { Text("\(Int(c))%").foregroundStyle(coral) }
                            // Working/waiting: how long this turn has been running. Done: the time it
                            // finished, which doesn't tick (like Claude Code's "done 6:19 PM").
                            if s.phase == .done {
                                Text((s.finishedAt ?? s.updated).formatted(date: .omitted, time: .shortened))
                                    .foregroundStyle(.white.opacity(0.3))
                            } else {
                                TimelineView(.animation(minimumInterval: 1, paused: !live)) { ctx in
                                    Text(Row.age.string(from: max(0, ctx.date.timeIntervalSince(s.turnStart ?? s.updated))) ?? "")
                                }
                                .foregroundStyle(.white.opacity(0.3))
                            }
                        }
                        .fontDesign(.rounded)
                        .opacity(hover && remove != nil ? 0 : 1) // the ✕ sits here
                    }
                    if let w = s.waitingText {
                        Text(w).foregroundStyle(coral).lineLimit(1)
                    } else if s.phase == .working, let a = s.activity {
                        HStack(spacing: 8) {
                            Text(a).foregroundStyle(.white.opacity(0.7)).shimmer().layoutPriority(1)
                            if let t = s.task { Text(t).foregroundStyle(.white.opacity(0.35)) }
                        }
                        .lineLimit(1)
                    } else if let t = s.task {
                        Text(t).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                    }
                }
            }
            .font(.system(size: 11))
            .monospacedDigit()
            .padding(.horizontal, 8)
            .frame(height: Row.height)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(hover ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // ✕ on hover, in place of the time. A sibling of the row's button, not inside it, so it
        // takes its own click.
        .overlay(alignment: .topTrailing) {
            if hover, let remove {
                Button(action: remove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .help("Remove from the list")
                .padding(.trailing, 6).padding(.top, 5)
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: hover)
        .onHover { hover = $0 }
    }

    // How full the session's context is, as a hairline ring around the status icon; coral past 80%
    // (it'll compact soon). Only drawn once the statusline has reported a number.
    @ViewBuilder var ring: some View {
        if let c = s.ctx {
            let f = min(1, max(0, c / 100))
            ZStack {
                Circle().stroke(Color.white.opacity(0.08), lineWidth: 1.5)
                Circle().trim(from: 0, to: f)
                    .stroke(f >= 0.8 ? coral : Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 19, height: 19)
            .animation(.easeOut(duration: 0.6), value: f)
            .help("Context \(Int(c))% full")
        }
    }

    @ViewBuilder var dot: some View {
        switch s.phase {
        case .working: Spinner()
        case .waiting: PulseDot().scaleEffect(1.15)
        // Bright until you've opened it; then it steps back.
        case .done: Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).opacity(s.unseen ? 1 : 0.35)
        }
    }
}
