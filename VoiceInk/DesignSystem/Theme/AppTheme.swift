import SwiftUI

/// Colours and sizes for the whole app.
///
/// The palette is borrowed from Callosum: a warm brown ("ink"), cream and mint, used flat.
/// Light mode is ink on cream; dark mode is cream on ink. Mint is the one bright colour.
enum AppTheme {
    enum Palette {
        static let ink = NSColor(srgbRed: 57 / 255, green: 47 / 255, blue: 37 / 255, alpha: 1)
        static let inkDeep = NSColor(srgbRed: 41 / 255, green: 33 / 255, blue: 26 / 255, alpha: 1)
        static let inkRaised = NSColor(srgbRed: 70 / 255, green: 58 / 255, blue: 46 / 255, alpha: 1)
        static let inkControl = NSColor(srgbRed: 84 / 255, green: 71 / 255, blue: 57 / 255, alpha: 1)
        static let cream = NSColor(srgbRed: 244 / 255, green: 238 / 255, blue: 232 / 255, alpha: 1)
        static let creamRaised = NSColor(srgbRed: 252 / 255, green: 249 / 255, blue: 245 / 255, alpha: 1)
        static let creamSunk = NSColor(srgbRed: 232 / 255, green: 223 / 255, blue: 213 / 255, alpha: 1)
        static let mint = NSColor(srgbRed: 154 / 255, green: 225 / 255, blue: 212 / 255, alpha: 1)
        static let teal = NSColor(srgbRed: 22 / 255, green: 122 / 255, blue: 106 / 255, alpha: 1)
        static let terracotta = NSColor(srgbRed: 200 / 255, green: 100 / 255, blue: 60 / 255, alpha: 1)
        static let clay = NSColor(srgbRed: 226 / 255, green: 140 / 255, blue: 102 / 255, alpha: 1)
        static let sand = NSColor(srgbRed: 190 / 255, green: 166 / 255, blue: 138 / 255, alpha: 1)
        static let ochre = NSColor(srgbRed: 214 / 255, green: 164 / 255, blue: 72 / 255, alpha: 1)
    }

    /// The three brand colours as fixed values, for surfaces that look the same in both modes.
    enum Brand {
        static let ink = Color(nsColor: Palette.ink)
        static let cream = Color(nsColor: Palette.cream)
        static let mint = Color(nsColor: Palette.mint)
    }

    static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return isDark ? dark : light
        })
    }

    /// Ink in light mode and cream in dark mode, at the given strength.
    private static func line(_ light: CGFloat, _ dark: CGFloat? = nil) -> Color {
        dynamic(
            light: Palette.ink.withAlphaComponent(light),
            dark: Palette.cream.withAlphaComponent(dark ?? light)
        )
    }

    enum Accent {
        /// Mint is too pale to read on cream, so light mode uses its dark teal.
        static let primary = AppTheme.dynamic(light: Palette.teal, dark: Palette.mint)
        static let fillSubtle = primary.opacity(0.12)
        static let fill = primary.opacity(0.18)
        static let fillStrong = primary.opacity(0.32)
        static let border = primary.opacity(0.55)
        static let disabled = primary.opacity(0.50)
        static let foreground = primary.opacity(0.80)
        static let strong = primary.opacity(0.90)
        static let shadow = Color.clear
    }

    enum Surface {
        static let card = AppTheme.dynamic(light: Palette.creamRaised, dark: Palette.inkRaised)
        static let materialCard = card
        static let subtle = AppTheme.line(0.05, 0.06)
        static let controlActive = AppTheme.dynamic(light: Palette.creamSunk, dark: Palette.inkControl)
        static let control = AppTheme.dynamic(light: Palette.creamRaised, dark: Palette.inkRaised)
        static let window = AppTheme.dynamic(light: Palette.cream, dark: Palette.inkDeep)
        static let sidePanelOverlay = window.opacity(0.60)
        static let clear = Color.clear
    }

    enum Border {
        static let subtle = AppTheme.line(0.16)
        static let card = AppTheme.line(0.24)
        static let control = AppTheme.line(0.30)
        static let tint = AppTheme.line(0.14)
        static let sidePanelOuter = Brand.cream.opacity(0.14)
    }

    enum Selection {
        static let fill = AppTheme.dynamic(
            light: Palette.mint.withAlphaComponent(0.55),
            dark: Palette.mint.withAlphaComponent(0.22)
        )
        static let border = AppTheme.dynamic(light: Palette.ink.withAlphaComponent(0.70), dark: Palette.mint)
        static let foreground = Text.primary
    }

    enum Status {
        static let success = Brand.cream.opacity(0.90)
        static let positive = AppTheme.dynamic(light: Palette.teal, dark: Palette.mint)
        static let info = Brand.cream.opacity(0.80)
        static let infoStrong = AppTheme.dynamic(light: Palette.teal, dark: Palette.mint)
        static let warning = Brand.cream.opacity(0.90)
        static let warningStrong = AppTheme.dynamic(light: Palette.terracotta, dark: Palette.ochre)
        static let error = AppTheme.dynamic(
            light: NSColor(srgbRed: 178 / 255, green: 52 / 255, blue: 40 / 255, alpha: 1),
            dark: NSColor(srgbRed: 240 / 255, green: 112 / 255, blue: 92 / 255, alpha: 1)
        )
    }

    enum Data {
        static let transcript = AppTheme.dynamic(light: Palette.ink, dark: Palette.cream)
        static let audio = AppTheme.dynamic(light: Palette.teal, dark: Palette.mint)
        static let enhancement = AppTheme.dynamic(light: Palette.terracotta, dark: Palette.clay)
        static let purple = Color(nsColor: Palette.sand)
        static let yellow = Color(nsColor: Palette.ochre)
        static let orange = AppTheme.dynamic(light: Palette.terracotta, dark: Palette.clay)
    }

    enum Insights {
        static let page = Surface.window
        static let card = Surface.card
        static let elevated = AppTheme.dynamic(light: Palette.creamRaised, dark: Palette.inkControl)
        static let hover = AppTheme.line(0.05)
        static let border = AppTheme.Border.card
        static let productivity = AppTheme.dynamic(light: Palette.teal, dark: Palette.mint)
        static let activity = AppTheme.dynamic(light: Palette.terracotta, dark: Palette.clay)
        static let selection = Selection.fill
        static let selectionText = Text.primary
        static let grid = AppTheme.line(0.10)
    }

    enum Sidebar {
        /// The sidebar is ink in both modes.
        static let background = Brand.ink
        static let text = Brand.cream
        static let textMuted = Brand.cream.opacity(0.62)
        static let selectedFill = Brand.mint
        static let selectedText = Brand.ink
        static let rule = Brand.cream.opacity(0.30)

        static let dashboard = Accent.primary
        static let modes = Accent.primary
        static let models = Accent.primary
        static let audio = Accent.primary
        static let dictionary = Accent.primary
        static let transcribeAudio = Accent.primary
        static let fallback = Text.secondary
        static let license = Status.positive
    }

    enum Waveform {
        static let hoverBubble = Text.primary.opacity(0.74)
        static let hoverMarker = Text.primary.opacity(0.68)
        static let playedLower = Accent.primary
        static let playedUpper = Accent.primary.opacity(0.80)
        static let unplayedLower = Text.primary.opacity(0.30)
        static let unplayedUpper = Text.primary.opacity(0.20)
    }

    enum Text {
        static let primary = AppTheme.dynamic(light: Palette.ink, dark: Palette.cream)
        static let secondary = AppTheme.line(0.68)
        static let muted = AppTheme.line(0.50)
        static let disabled = AppTheme.line(0.34)
        /// Text on a fill of `Accent.primary`: cream on teal, ink on mint.
        static let onAccent = AppTheme.dynamic(light: Palette.creamRaised, dark: Palette.ink)
    }

    enum NativeText {
        static let primary = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? Palette.cream : Palette.ink
        }
    }

    enum Action {
        /// The main button is the recorder pill's colours: mint with ink on it, in both modes.
        static let primaryFill = Brand.mint
        static let primaryForeground = Brand.ink
        static let primaryBorder = AppTheme.dynamic(light: Palette.ink, dark: Palette.mint)
        static let destructiveFill = Status.error
        static let destructiveForeground = AppTheme.dynamic(light: Palette.creamRaised, dark: Palette.inkDeep)
        static let secondaryForeground = Text.primary
        static let disabledFill = Surface.controlActive
        static let disabledForeground = Text.disabled
    }

    enum Radius {
        static let control: CGFloat = 9
        static let card: CGFloat = 10
        static let pill: CGFloat = 22
    }

    enum Font {
        /// Screen titles are set in a serif, everything else stays in the system face.
        static func title(_ size: CGFloat) -> SwiftUI.Font {
            .system(size: size, weight: .semibold, design: .serif)
        }

        /// Small capital labels, as on a schematic.
        static func label(_ size: CGFloat = 10) -> SwiftUI.Font {
            .system(size: size, weight: .medium, design: .monospaced)
        }
    }
}
