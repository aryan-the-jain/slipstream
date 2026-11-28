import SwiftUI

/// The small recorder shown while dictating: a hairline with beads on it.
/// Speaking pushes the beads out on thin stems; while the text is being
/// worked on, a node travels along the line and the beads light up as it passes.
struct CompactRecorderPill: View {
    enum Phase: Equatable {
        case waiting
        case listening
        case transcribing
        case enhancing
    }

    static let size = CGSize(width: 76, height: 22)

    let phase: Phase
    /// Current input level, 0...1.
    let level: () -> Double

    @State private var hasAppeared = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            CompactRecorderPillFrame(
                phase: phase,
                level: phase == .listening ? level() : 0,
                time: timeline.date.timeIntervalSinceReferenceDate
            )
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .scaleEffect(hasAppeared ? 1 : 0.55)
        .opacity(hasAppeared ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                hasAppeared = true
            }
        }
    }
}

/// One frame of the pill. Kept free of clocks and app state so it can be
/// rendered to an image on its own.
struct CompactRecorderPillFrame: View {
    let phase: CompactRecorderPill.Phase
    let level: Double
    let time: TimeInterval

    private static let ink = Color(red: 57 / 255, green: 47 / 255, blue: 37 / 255)
    private static let cream = Color(red: 244 / 255, green: 238 / 255, blue: 232 / 255)
    private static let mint = Color(red: 154 / 255, green: 225 / 255, blue: 212 / 255)

    private static let beadCount = 9
    private static let beadSpacing: CGFloat = 5
    private static let maxStem: CGFloat = 6.5

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .background(Self.ink)
        .clipShape(Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(Self.cream.opacity(0.16), lineWidth: 0.5))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let midY = size.height / 2
        let lineStart: CGFloat = 10
        let lineEnd = size.width - 10
        let firstBead = (size.width - CGFloat(Self.beadCount - 1) * Self.beadSpacing) / 2

        // Hairline.
        var line = Path()
        line.move(to: CGPoint(x: lineStart, y: midY))
        line.addLine(to: CGPoint(x: lineEnd, y: midY))
        context.stroke(line, with: .color(Self.cream.opacity(0.35)), lineWidth: 0.5)

        let traveller = travellerX(from: lineStart, to: lineEnd)

        // Beads and their stems.
        for index in 0..<Self.beadCount {
            let x = firstBead + CGFloat(index) * Self.beadSpacing
            let direction: CGFloat = index.isMultiple(of: 2) ? -1 : 1
            let (length, opacity) = bead(index: index, x: x, traveller: traveller)
            let tip = CGPoint(x: x, y: midY + direction * length)

            if length > 0.4 {
                var stem = Path()
                stem.move(to: CGPoint(x: x, y: midY))
                stem.addLine(to: tip)
                context.stroke(stem, with: .color(Self.cream.opacity(opacity * 0.8)), lineWidth: 0.8)
            }
            let radius: CGFloat = 1.25
            context.fill(
                Path(ellipseIn: CGRect(x: tip.x - radius, y: tip.y - radius, width: radius * 2, height: radius * 2)),
                with: .color(Self.cream.opacity(opacity))
            )
        }

        // Left terminal: a dot that is mint and breathing while listening.
        let listening = phase == .listening
        let breath = listening ? 0.75 + 0.25 * sin(time * 3.2) : 1
        let dotRadius: CGFloat = 2.1
        context.fill(
            Path(ellipseIn: CGRect(
                x: lineStart - dotRadius, y: midY - dotRadius, width: dotRadius * 2, height: dotRadius * 2)),
            with: .color((listening ? Self.mint : Self.cream).opacity(listening ? breath : 0.45))
        )

        // Right terminal: a diamond.
        let half: CGFloat = 2.4
        var diamond = Path()
        diamond.move(to: CGPoint(x: lineEnd, y: midY - half))
        diamond.addLine(to: CGPoint(x: lineEnd + half, y: midY))
        diamond.addLine(to: CGPoint(x: lineEnd, y: midY + half))
        diamond.addLine(to: CGPoint(x: lineEnd - half, y: midY))
        diamond.closeSubpath()
        context.fill(diamond, with: .color(Self.cream.opacity(0.7)))

        // The travelling node.
        if let traveller {
            let radius: CGFloat = 2.3
            let colour = phase == .enhancing ? Self.mint : Self.cream
            context.fill(
                Path(ellipseIn: CGRect(
                    x: traveller - radius, y: midY - radius, width: radius * 2, height: radius * 2)),
                with: .color(colour)
            )
        }
    }

    /// Where the travelling node is, or nil when nothing is being processed.
    private func travellerX(from start: CGFloat, to end: CGFloat) -> CGFloat? {
        let period: Double
        switch phase {
        case .transcribing: period = 0.9
        case .enhancing: period = 1.3
        case .waiting, .listening: return nil
        }
        let progress = (time / period).truncatingRemainder(dividingBy: 1)
        let eased = progress * progress * (3 - 2 * progress)
        return start + (end - start) * CGFloat(eased)
    }

    /// Stem length and opacity for one bead.
    private func bead(index: Int, x: CGFloat, traveller: CGFloat?) -> (CGFloat, Double) {
        switch phase {
        case .waiting:
            return (0, 0.4)
        case .listening:
            let loudness = pow(max(0, min(1, level)), 0.7)
            let centre = Double(Self.beadCount - 1) / 2
            let envelope = 1 - 0.45 * abs(Double(index) - centre) / centre
            let speed = 6.0 + Double(index % 3) * 1.7
            let wave = 0.45 + 0.55 * (0.5 + 0.5 * sin(time * speed + Double(index) * 1.3))
            let length = Self.maxStem * CGFloat(loudness * envelope * wave)
            return (length, 0.55 + 0.45 * loudness)
        case .transcribing, .enhancing:
            guard let traveller else { return (0, 0.4) }
            let distance = Double(x - traveller) / 7
            let near = exp(-distance * distance)
            return (0, 0.3 + 0.7 * near)
        }
    }
}
