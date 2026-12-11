import SwiftUI

struct NotchView: View {
    @ObservedObject var store: Store
    @ObservedObject var tokens: Tokens
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let onSize: (CGSize) -> Void
    static let openWidth: CGFloat = 460

    // Left wing: Nib (and the mug). Right wing: the working spinner and count, then who waits or
    // is done. The shape is symmetric around the notch, so both wings take the wider one's width.
    var wing: CGFloat {
        let left: CGFloat = 38 + (store.keepAwake != nil ? 17 : 0)
        let named = store.waitingName != nil || store.doneName != nil
        let right: CGFloat = (named ? 130 : 8) + (store.working > 0 ? 30 : 0)
        return max(left, right)
    }

    @State private var panelHeight: CGFloat = 0

    // Two beats, like a real notch: the black shape springs open first, then the content
    // fades in. Closing plays it backwards: content fades out fast, then the shape shrinks.
    // The panel is always laid out (just invisible), so its height is known before opening
    // and the shape springs straight to its final size.
    var body: some View {
        let open = store.expanded
        let ear: CGFloat = open ? 14 : 6
        let width = (open ? Self.openWidth : notchWidth + 2 * wing) + 2 * ear
        let height = open ? notchHeight + panelHeight : notchHeight
        let shape = NotchShape(top: ear, bottom: open ? 22 : 10)

        VStack(spacing: 0) {
            closedBar(open: open)
                .frame(width: width - 2 * ear, height: notchHeight)
                .contentShape(Rectangle())
                .onTapGesture { store.hovering = true }
            panel
                .frame(width: Self.openWidth)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { panelHeight = $0 }
                .opacity(open ? 1 : 0)
                .offset(y: open ? 0 : -6)
                .animation(open ? .easeOut(duration: 0.2).delay(0.13) : .easeIn(duration: 0.07), value: open)
                .allowsHitTesting(open)
                .environment(\.live, open)
        }
        .frame(width: width, height: height, alignment: .top)
        .background(shape.fill(Color.black))
        .clipShape(shape)
        .background(alignment: .top) {
            if store.waitingName != nil && !open {
                NotchGlow(width: width).offset(y: notchHeight - 34).allowsHitTesting(false).transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: store.waitingName != nil && !open)
        .preference(key: SizeKey.self, value: CGSize(width: width, height: height)) // target size, for hit-testing
        .onPreferenceChange(SizeKey.self, perform: onSize)
        .foregroundStyle(.white)
        .animation(open ? .spring(response: 0.4, dampingFraction: 0.82)
                        : .spring(response: 0.3, dampingFraction: 0.92).delay(0.05), value: open)
        .animation(spring, value: wing)
        .animation(spring, value: panelHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    func closedBar(open: Bool) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                if !open { Mascot(mood: store.mood, size: 22, still: true).padding(.trailing, 2) }
                if store.keepAwake != nil { CoffeeCup().help("Kept awake by \(store.keepAwake ?? "")") }
                Spacer(minLength: 0)
            }
            Spacer(minLength: notchWidth)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                if store.working > 0 {
                    HStack(spacing: 4) { Spinner(size: 8); Text("\(store.working)").fixedSize() }
                        .padding(.trailing, store.waitingName != nil || store.doneName != nil ? 4 : 0)
                }
                if let name = store.waitingName {
                    if !open { Marquee(text: "\(name) needs you").foregroundStyle(coral) }
                    Text("\(store.waiting)").fixedSize().foregroundStyle(coral)
                    PulseDot()
                } else if let name = store.doneName {
                    // A finished turn waits for your reply: named in white, not coral (coral asks for a decision).
                    if !open { Marquee(text: "\(name) is done", color: .white) }
                    if store.unseenCount > 1 { Text("\(store.unseenCount)").fixedSize() }
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
                }
            }
        }
        .padding(.horizontal, 8)
        .font(.system(size: 11, weight: .semibold, design: .rounded))
        .monospacedDigit()
    }

    var panel: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Two cards at a time keeps the panel inside its window; the next appears when one is answered.
            ForEach(store.approvals.prefix(2)) { a in
                RequestCard(a: a, store: store, project: store.sessions[a.session]?.project ?? "Claude")
                    .padding(.bottom, 4)
            }
            if store.approvals.count > 2 {
                Text("+\(store.approvals.count - 2) more waiting").font(.system(size: 11)).foregroundStyle(coral)
                    .padding(.horizontal, 8).padding(.bottom, 4)
            }
            if !store.sessions.isEmpty || store.showTokens { header }
            if store.showTokens {
                TokensView(tokens: tokens)
            } else {
                // Up to 6 rows show at once; the rest scroll.
                let rows = store.sorted
                ScrollView {
                    VStack(spacing: 0) { ForEach(rows) { s in
                        Row(s: s, action: { store.open(s) }, remove: { withAnimation(spring) { store.remove(s.id) } })
                    } }
                }
                .scrollIndicators(.never)
                .frame(height: CGFloat(min(rows.count, 6)) * Row.height)
                if store.sessions.isEmpty {
                    VStack(spacing: 6) {
                        Mascot(mood: .idle, size: 64)
                        Text("All quiet").font(.system(size: 12, weight: .semibold, design: .rounded))
                        Text("Start a Claude session and I'll keep watch.")
                            .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                }
            }
            footer
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    // Nib and a one-line summary of everything at once.
    var header: some View {
        let n = store.sessions.count, mood = store.mood
        let title = switch mood {
        case .alert: store.waiting == 1 ? "\(store.waitingName ?? "An agent") needs you" : "\(store.waiting) agents need you"
        case .busy: store.working == 1 ? "1 agent working" : "\(store.working) agents working"
        case .happy: "All done"
        case .idle: "All quiet"
        }
        return HStack(spacing: 10) {
            Mascot(mood: mood, size: 34, caffeinated: store.keepAwake != nil)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(mood == .alert ? coral : .white)
                Text((n == 1 ? "1 session" : "\(n) sessions") + (store.unseen ? " · \(store.unseenCount) finished" : "") + (store.keepAwake.map { " · kept awake by \($0)" } ?? ""))
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
            }
            Spacer()
            if store.finished > 0, !store.showTokens {
                Button { withAnimation(spring) { store.clearFinished() } } label: {
                    Text("Clear \(store.finished) done")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.6))
                        .padding(.horizontal, 9).frame(height: 22)
                        .background(Capsule().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Remove finished sessions from the list")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 2)
        .contentTransition(.numericText())
        .animation(spring, value: title)
    }

    var footer: some View {
        HStack(spacing: 16) {
            if let l = store.fiveHour { LimitView(name: "5h", l: l) }
            if let l = store.weekly { LimitView(name: "Week", l: l) }
            Spacer()
            Button {
                store.showTokens.toggle()
                if store.showTokens { tokens.refresh() }
            } label: {
                Image(systemName: store.showTokens ? "list.bullet" : "chart.bar.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 26, height: 22)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help(store.showTokens ? "Sessions" : "Token history")
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
    }
}
