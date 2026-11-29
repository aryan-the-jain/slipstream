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
    private static let maxStem: CGFloat = 7.5

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
        .background(Self.mint)
        .clipShape(Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(Self.ink, lineWidth: 1))
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let midY = size.height / 2
        let lineStart: CGFloat = 10
        let lineEnd = size.width - 10
        let firstBead = (size.width - CGFloat(Self.beadCount - 1) * Self.beadSpacing) / 2
        let traveller = travellerX(from: lineStart, to: lineEnd)

        // A band of cream light that follows the travelling node.
        if let traveller {
            let band = CGRect(x: traveller - 16, y: 0, width: 32, height: size.height)
            context.fill(
                Path(band),
                with: .linearGradient(
                    Gradient(colors: [Self.cream.opacity(0), Self.cream.opacity(0.75), Self.cream.opacity(0)]),
                    startPoint: CGPoint(x: band.minX, y: midY),
                    endPoint: CGPoint(x: band.maxX, y: midY))
            )
        }

        // Hairline.
        var line = Path()
        line.move(to: CGPoint(x: lineStart, y: midY))
        line.addLine(to: CGPoint(x: lineEnd, y: midY))
        context.stroke(line, with: .color(Self.ink.opacity(0.55)), lineWidth: 0.6)

        // Beads and their stems.
        for index in 0..<Self.beadCount {
            let x = firstBead + CGFloat(index) * Self.beadSpacing
            let direction: CGFloat = index.isMultiple(of: 2) ? -1 : 1
            let (length, swell) = bead(index: index, x: x, traveller: traveller)
            let tip = CGPoint(x: x, y: midY + direction * length)

            if length > 0.4 {
                var stem = Path()
                stem.move(to: CGPoint(x: x, y: midY))
                stem.addLine(to: tip)
                context.stroke(stem, with: .color(Self.ink), lineWidth: 1)
            }
            let radius: CGFloat = 1.3 + 0.9 * CGFloat(swell)
            context.fill(
                Path(ellipseIn: CGRect(x: tip.x - radius, y: tip.y - radius, width: radius * 2, height: radius * 2)),
                with: .color(Self.ink)
            )
        }

        // Left terminal: a dot with a cream ring that pulses outwards while listening.
        let dotRadius: CGFloat = 2.3
        if phase == .listening {
            let pulse = (time * 0.9).truncatingRemainder(dividingBy: 1)
            let ring = dotRadius + 3.6 * CGFloat(pulse)
            context.stroke(
                Path(ellipseIn: CGRect(x: lineStart - ring, y: midY - ring, width: ring * 2, height: ring * 2)),
                with: .color(Self.cream.opacity(1 - pulse)), lineWidth: 1.2)
        }
        context.fill(
            Path(ellipseIn: CGRect(
                x: lineStart - dotRadius, y: midY - dotRadius, width: dotRadius * 2, height: dotRadius * 2)),
            with: .color(Self.ink)
        )

        // Right terminal: a diamond.
        let half: CGFloat = 2.7
        var diamond = Path()
        diamond.move(to: CGPoint(x: lineEnd, y: midY - half))
        diamond.addLine(to: CGPoint(x: lineEnd + half, y: midY))
        diamond.addLine(to: CGPoint(x: lineEnd, y: midY + half))
        diamond.addLine(to: CGPoint(x: lineEnd - half, y: midY))
        diamond.closeSubpath()
        context.fill(diamond, with: .color(Self.ink))

        // The travelling node: solid ink while transcribing, a cream core while cleaning up.
        if let traveller {
            let radius: CGFloat = 3
            let node = CGRect(x: traveller - radius, y: midY - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: node), with: .color(Self.ink))
            if phase == .enhancing {
                context.fill(Path(ellipseIn: node.insetBy(dx: 1.3, dy: 1.3)), with: .color(Self.cream))
            }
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

    /// Stem length and how much the bead swells (0...1) for one bead.
    private func bead(index: Int, x: CGFloat, traveller: CGFloat?) -> (CGFloat, Double) {
        switch phase {
        case .waiting:
            return (0, 0)
        case .listening:
            let loudness = pow(max(0, min(1, level)), 0.7)
            let centre = Double(Self.beadCount - 1) / 2
            let envelope = 1 - 0.45 * abs(Double(index) - centre) / centre
            let speed = 6.0 + Double(index % 3) * 1.7
            let wave = 0.45 + 0.55 * (0.5 + 0.5 * sin(time * speed + Double(index) * 1.3))
            // A small idle ripple keeps the line alive between words.
            let idle = 0.9 * (0.5 + 0.5 * sin(time * 2.4 - Double(index) * 0.7))
            let length = max(CGFloat(idle), Self.maxStem * CGFloat(loudness * envelope * wave))
            return (length, 0.25 * loudness)
        case .transcribing, .enhancing:
            guard let traveller else { return (0, 0) }
            // The beads rise in the node's wake, a little behind it, so they never merge with it.
            let distance = Double(x - traveller + 10) / 5
            let wake = exp(-distance * distance)
            return (CGFloat(3.4 * wake), 0)
        }
    }
}
