import SwiftUI

/// A hairline that starts at a dot and ends at a diamond: the mark that runs through the app.
struct TerminalRule: View {
    var color: Color = AppTheme.Border.control
    var accent: Color? = nil

    var body: some View {
        Canvas { context, size in
            let midY = size.height / 2
            let dot: CGFloat = 2.2
            let half: CGFloat = 2.8

            var line = Path()
            line.move(to: CGPoint(x: dot * 2, y: midY))
            line.addLine(to: CGPoint(x: size.width - half, y: midY))
            context.stroke(line, with: .color(color), lineWidth: 0.75)

            context.fill(
                Path(ellipseIn: CGRect(x: 0, y: midY - dot, width: dot * 2, height: dot * 2)),
                with: .color(accent ?? color)
            )

            var diamond = Path()
            diamond.move(to: CGPoint(x: size.width - half, y: midY - half))
            diamond.addLine(to: CGPoint(x: size.width, y: midY))
            diamond.addLine(to: CGPoint(x: size.width - half, y: midY + half))
            diamond.addLine(to: CGPoint(x: size.width - half * 2, y: midY))
            diamond.closeSubpath()
            context.fill(diamond, with: .color(color))
        }
        .frame(height: 7)
        .accessibilityHidden(true)
    }
}
