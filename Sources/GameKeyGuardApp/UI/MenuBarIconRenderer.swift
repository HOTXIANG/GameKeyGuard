import AppKit
import GameKeyGuardCore
import SwiftUI

enum MenuBarIconRenderer {
    static let canvasSize = NSSize(width: 20, height: 18)

    static func menuBarImage(for state: AppState) -> NSImage {
        let image = NSImage(size: canvasSize, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else {
                return false
            }
            drawMenuBarIcon(for: state, in: rect, context: context)
            return true
        }
        image.isTemplate = true
        return image
    }

    static func drawMenuBarIcon(for state: AppState, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.minY)
        context.setShouldAntialias(true)
        context.setAllowsAntialiasing(true)

        switch state {
        case .idle:
            drawShieldKeyboardOutline(context: context, shieldLineWidth: 1.45)

        case .paused:
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            drawShieldKeyboardOutline(context: context, shieldLineWidth: 1.35)
            drawPauseSlash(context: context)
            context.endTransparencyLayer()

        case .gamingActive:
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.addPath(shieldPath())
            context.setFillColor(NSColor.black.cgColor)
            context.fillPath()

            context.setBlendMode(.destinationOut)
            context.setFillColor(NSColor.black.cgColor)
            for keyRect in shieldKeycapRects() {
                context.addPath(CGPath(roundedRect: keyRect, cornerWidth: 0.55, cornerHeight: 0.55, transform: nil))
            }
            context.fillPath()
            context.endTransparencyLayer()

        case .typingInGame:
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            let bodyRect = CGRect(x: 1.4, y: 3.1, width: 17.2, height: 11.2)
            let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
            context.addPath(bodyPath)
            context.setStrokeColor(NSColor.black.cgColor)
            context.setLineWidth(1.4)
            context.strokePath()

            context.setFillColor(NSColor.black.cgColor)
            for keyRect in typingKeycapRects() {
                context.addPath(CGPath(roundedRect: keyRect, cornerWidth: 0.55, cornerHeight: 0.55, transform: nil))
            }
            context.fillPath()

            // Active status dot at top-right with crisp transparent halo.
            let dotCenter = CGPoint(x: 16.9, y: 14.3)
            let haloRadius: CGFloat = 3.05
            let dotRadius: CGFloat = 2.0
            context.setBlendMode(.destinationOut)
            context.fillEllipse(
                in: CGRect(
                    x: dotCenter.x - haloRadius,
                    y: dotCenter.y - haloRadius,
                    width: haloRadius * 2,
                    height: haloRadius * 2
                )
            )
            context.setBlendMode(.normal)
            context.setFillColor(NSColor.black.cgColor)
            context.fillEllipse(
                in: CGRect(
                    x: dotCenter.x - dotRadius,
                    y: dotCenter.y - dotRadius,
                    width: dotRadius * 2,
                    height: dotRadius * 2
                )
            )
            context.endTransparencyLayer()
        }

        context.restoreGState()
    }

    private static func drawShieldKeyboardOutline(context: CGContext, shieldLineWidth: CGFloat) {
        context.addPath(shieldPath())
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(shieldLineWidth)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.strokePath()

        context.setFillColor(NSColor.black.cgColor)
        for keyRect in shieldKeycapRects() {
            context.addPath(CGPath(roundedRect: keyRect, cornerWidth: 0.55, cornerHeight: 0.55, transform: nil))
        }
        context.fillPath()
    }

    private static func drawPauseSlash(context: CGContext) {
        let start = CGPoint(x: 3.0, y: 2.8)
        let end = CGPoint(x: 17.0, y: 15.6)

        context.setBlendMode(.destinationOut)
        context.setLineWidth(3.3)
        context.setLineCap(.round)
        context.move(to: start)
        context.addLine(to: end)
        context.strokePath()

        context.setBlendMode(.normal)
        context.setStrokeColor(NSColor.black.cgColor)
        context.setLineWidth(1.45)
        context.setLineCap(.round)
        context.move(to: start)
        context.addLine(to: end)
        context.strokePath()
    }

    private static func shieldPath() -> CGPath {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 10.0, y: 16.45))
        path.addCurve(
            to: CGPoint(x: 16.45, y: 13.9),
            control1: CGPoint(x: 12.15, y: 16.35),
            control2: CGPoint(x: 14.55, y: 14.95)
        )
        path.addCurve(
            to: CGPoint(x: 15.9, y: 8.15),
            control1: CGPoint(x: 16.65, y: 11.75),
            control2: CGPoint(x: 16.5, y: 9.85)
        )
        path.addCurve(
            to: CGPoint(x: 10.45, y: 1.75),
            control1: CGPoint(x: 15.1, y: 5.55),
            control2: CGPoint(x: 12.9, y: 3.05)
        )
        path.addQuadCurve(
            to: CGPoint(x: 9.55, y: 1.75),
            control: CGPoint(x: 10.0, y: 1.48)
        )
        path.addCurve(
            to: CGPoint(x: 4.1, y: 8.15),
            control1: CGPoint(x: 7.1, y: 3.05),
            control2: CGPoint(x: 4.9, y: 5.55)
        )
        path.addCurve(
            to: CGPoint(x: 3.55, y: 13.9),
            control1: CGPoint(x: 3.5, y: 9.85),
            control2: CGPoint(x: 3.35, y: 11.75)
        )
        path.addCurve(
            to: CGPoint(x: 10.0, y: 16.45),
            control1: CGPoint(x: 5.45, y: 14.95),
            control2: CGPoint(x: 7.85, y: 16.35)
        )
        path.closeSubpath()
        return path
    }

    private static func shieldKeycapRects() -> [CGRect] {
        [
            // Top row: 3 miniature keycaps
            CGRect(x: 6.0, y: 9.85, width: 2.05, height: 2.05),
            CGRect(x: 8.975, y: 9.85, width: 2.05, height: 2.05),
            CGRect(x: 11.95, y: 9.85, width: 2.05, height: 2.05),
            // Bottom row: wide spacebar keycap
            CGRect(x: 6.55, y: 6.65, width: 6.9, height: 1.85),
        ]
    }

    private static func typingKeycapRects() -> [CGRect] {
        [
            // Top row: 4 compact keys
            CGRect(x: 3.55, y: 9.25, width: 2.25, height: 2.1),
            CGRect(x: 6.75, y: 9.25, width: 2.25, height: 2.1),
            CGRect(x: 9.95, y: 9.25, width: 2.25, height: 2.1),
            CGRect(x: 13.15, y: 9.25, width: 2.25, height: 2.1),
            // Bottom row: wide spacebar
            CGRect(x: 4.95, y: 5.4, width: 10.1, height: 2.15),
        ]
    }
}

struct ShieldKeyboardBadgeView: View {
    let state: AppState
    let accentColor: Color
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [accentColor.opacity(0.28), accentColor.opacity(0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.45), accentColor.opacity(0.28)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.75
                        )
                )

            badgeGlyph
                .frame(width: size * 0.62, height: size * 0.56)
                .foregroundStyle(accentColor)
        }
        .frame(width: size, height: size)
        .shadow(color: accentColor.opacity(0.18), radius: size * 0.16, y: size * 0.06)
    }

    @ViewBuilder
    private var badgeGlyph: some View {
        if state == .typingInGame {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: size * 0.09, style: .continuous)
                    .strokeBorder(accentColor, lineWidth: max(1.3, size * 0.048))
                    .frame(width: size * 0.58, height: size * 0.39)
                    .overlay {
                        VStack(spacing: size * 0.055) {
                            HStack(spacing: size * 0.055) {
                                ForEach(0..<4, id: \.self) { _ in
                                    RoundedRectangle(cornerRadius: size * 0.025, style: .continuous)
                                        .fill(accentColor)
                                        .frame(width: size * 0.075, height: size * 0.07)
                                }
                            }
                            RoundedRectangle(cornerRadius: size * 0.03, style: .continuous)
                                .fill(accentColor)
                                .frame(width: size * 0.34, height: size * 0.072)
                        }
                    }

                Circle()
                    .fill(accentColor)
                    .frame(width: size * 0.12, height: size * 0.12)
                    .offset(x: size * 0.04, y: -size * 0.045)
            }
        } else {
            ZStack {
                BadgeShieldShape()
                    .fill(state == .gamingActive ? accentColor : accentColor.opacity(0.14))
                if state != .gamingActive {
                    BadgeShieldShape()
                        .stroke(accentColor, style: StrokeStyle(lineWidth: max(1.3, size * 0.048), lineCap: .round, lineJoin: .round))
                }

                VStack(spacing: size * 0.05) {
                    HStack(spacing: size * 0.045) {
                        ForEach(0..<3, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: size * 0.022, style: .continuous)
                                .fill(keycapColor)
                                .frame(width: size * 0.078, height: size * 0.076)
                        }
                    }
                    RoundedRectangle(cornerRadius: size * 0.026, style: .continuous)
                        .fill(keycapColor)
                        .frame(width: size * 0.26, height: size * 0.068)
                }
                .offset(y: -size * 0.015)

                if state == .paused {
                    Capsule(style: .continuous)
                        .fill(accentColor)
                        .frame(width: size * 0.56, height: max(1.5, size * 0.052))
                        .rotationEffect(.degrees(-42))
                }
            }
        }
    }

    private var keycapColor: Color {
        state == .gamingActive ? .white : accentColor
    }
}

private struct BadgeShieldShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: w * 0.5, y: h * 0.04))
        path.addCurve(
            to: CGPoint(x: w * 0.94, y: h * 0.21),
            control1: CGPoint(x: w * 0.65, y: h * 0.05),
            control2: CGPoint(x: w * 0.81, y: h * 0.14)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.90, y: h * 0.58),
            control1: CGPoint(x: w * 0.95, y: h * 0.35),
            control2: CGPoint(x: w * 0.94, y: h * 0.48)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.53, y: h * 0.96),
            control1: CGPoint(x: w * 0.84, y: h * 0.74),
            control2: CGPoint(x: w * 0.69, y: h * 0.88)
        )
        path.addQuadCurve(
            to: CGPoint(x: w * 0.47, y: h * 0.96),
            control: CGPoint(x: w * 0.5, y: h * 0.985)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.10, y: h * 0.58),
            control1: CGPoint(x: w * 0.31, y: h * 0.88),
            control2: CGPoint(x: w * 0.16, y: h * 0.74)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.06, y: h * 0.21),
            control1: CGPoint(x: w * 0.06, y: h * 0.48),
            control2: CGPoint(x: w * 0.05, y: h * 0.35)
        )
        path.addCurve(
            to: CGPoint(x: w * 0.5, y: h * 0.04),
            control1: CGPoint(x: w * 0.19, y: h * 0.14),
            control2: CGPoint(x: w * 0.35, y: h * 0.05)
        )
        path.closeSubpath()
        return path
    }
}
