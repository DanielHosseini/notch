import AppKit
import SwiftUI

// A slow band of light sweeping across text, for "work in progress" lines.
struct Shimmer: ViewModifier {
    @Environment(\.live) private var live

    func body(content: Content) -> some View {
        if live {
            content.overlay {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
                    let p = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                    GeometryReader { g in
                        let band = max(40, g.size.width * 0.35)
                        LinearGradient(colors: [.clear, .white, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: band)
                            .offset(x: (g.size.width + band * 2) * p - band)
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        } else {
            content
        }
    }
}

extension View {
    func shimmer() -> some View { modifier(Shimmer()) }
}

// Light tap on a Force Touch trackpad, for answers given from the notch.
func haptic() {
    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
}
