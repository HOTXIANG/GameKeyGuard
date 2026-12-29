import AppKit
import CoreGraphics
import Foundation

// Generates a macOS 27 Liquid Glass shield + keyboard AppIcon.icns.
// Usage: swift scripts/generate-icon.swift <output-icns-path> [--preview-png <path>]

let args = Array(CommandLine.arguments.dropFirst())
guard let outputICNSPath = args.first else {
    fputs("Usage: swift scripts/generate-icon.swift <output-icns-path> [--preview-png <path>]\n", stderr)
    exit(1)
}

var previewPNGPath: String?
if let idx = args.firstIndex(of: "--preview-png"), idx + 1 < args.count {
    previewPNGPath = args[idx + 1]
}

func makeCGColor(hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, alpha])!
}

func shieldPath(in rect: CGRect) -> CGPath {
    let w = rect.width
    let h = rect.height
    let ox = rect.minX
    let oy = rect.minY
    let p = CGMutablePath()
    // CoreGraphics bottom-up coordinates: top crest at oy + h * 0.96, bottom tip at oy + h * 0.04.
    p.move(to: CGPoint(x: ox + w * 0.50, y: oy + h * 0.96))
    p.addCurve(
        to: CGPoint(x: ox + w * 0.93, y: oy + h * 0.79),
        control1: CGPoint(x: ox + w * 0.65, y: oy + h * 0.95),
        control2: CGPoint(x: ox + w * 0.80, y: oy + h * 0.86)
    )
    p.addCurve(
        to: CGPoint(x: ox + w * 0.89, y: oy + h * 0.43),
        control1: CGPoint(x: ox + w * 0.95, y: oy + h * 0.66),
        control2: CGPoint(x: ox + w * 0.94, y: oy + h * 0.53)
    )
    p.addCurve(
        to: CGPoint(x: ox + w * 0.53, y: oy + h * 0.045),
        control1: CGPoint(x: ox + w * 0.83, y: oy + h * 0.27),
        control2: CGPoint(x: ox + w * 0.69, y: oy + h * 0.12)
    )
    p.addQuadCurve(
        to: CGPoint(x: ox + w * 0.47, y: oy + h * 0.045),
        control: CGPoint(x: ox + w * 0.50, y: oy + h * 0.02)
    )
    p.addCurve(
        to: CGPoint(x: ox + w * 0.11, y: oy + h * 0.43),
        control1: CGPoint(x: ox + w * 0.31, y: oy + h * 0.12),
        control2: CGPoint(x: ox + w * 0.17, y: oy + h * 0.27)
    )
    p.addCurve(
        to: CGPoint(x: ox + w * 0.07, y: oy + h * 0.79),
        control1: CGPoint(x: ox + w * 0.06, y: oy + h * 0.53),
        control2: CGPoint(x: ox + w * 0.05, y: oy + h * 0.66)
    )
    p.addCurve(
        to: CGPoint(x: ox + w * 0.50, y: oy + h * 0.96),
        control1: CGPoint(x: ox + w * 0.20, y: oy + h * 0.86),
        control2: CGPoint(x: ox + w * 0.35, y: oy + h * 0.95)
    )
    p.closeSubpath()
    return p
}

func drawGlassKeycap(
    ctx: CGContext,
    rect: CGRect,
    radius: CGFloat,
    accented: Bool,
    glyph: String? = nil,
    glyphSize: CGFloat = 0
) {
    let keyPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Soft contact shadow underneath keycap.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -rect.height * 0.14), blur: rect.height * 0.26, color: makeCGColor(hex: 0x020617, alpha: 0.45))
    ctx.addPath(keyPath)
    ctx.setFillColor(makeCGColor(hex: accented ? 0x10B981 : 0xFFFFFF, alpha: accented ? 0.30 : 0.20))
    ctx.fillPath()
    ctx.restoreGState()

    // Keycap base thickness lip (subtle 3D key skirt).
    let skirtRect = rect.offsetBy(dx: 0, dy: -rect.height * 0.08)
    let skirtPath = CGPath(roundedRect: skirtRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.saveGState()
    ctx.addPath(skirtPath)
    ctx.setFillColor(makeCGColor(hex: accented ? 0x065F46 : 0x0F172A, alpha: accented ? 0.65 : 0.42))
    ctx.fillPath()
    ctx.restoreGState()

    // Keycap top frosted glass face.
    ctx.saveGState()
    ctx.addPath(keyPath)
    ctx.clip()

    let fillColors: [CGColor] = accented
        ? [makeCGColor(hex: 0x6EE7B7, alpha: 0.96), makeCGColor(hex: 0x10B981, alpha: 0.92), makeCGColor(hex: 0x059669, alpha: 0.94)]
        : [makeCGColor(hex: 0xFFFFFF, alpha: 0.94), makeCGColor(hex: 0xE2E8F0, alpha: 0.84), makeCGColor(hex: 0xCBD5E1, alpha: 0.80)]
    let gradient = CGGradient(colorsSpace: colorSpace, colors: fillColors as CFArray, locations: [0.0, 0.55, 1.0])!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: rect.minX, y: rect.maxY),
        end: CGPoint(x: rect.maxX, y: rect.minY),
        options: []
    )

    // Subtle top specular sheen band.
    let sheenRect = CGRect(x: rect.minX, y: rect.midY + rect.height * 0.02, width: rect.width, height: rect.height * 0.50)
    let sheenGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [makeCGColor(hex: 0xFFFFFF, alpha: 0.55), makeCGColor(hex: 0xFFFFFF, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        sheenGrad,
        start: CGPoint(x: rect.midX, y: sheenRect.maxY),
        end: CGPoint(x: rect.midX, y: sheenRect.minY),
        options: []
    )
    ctx.restoreGState()

    // Crisp rim bevel.
    ctx.saveGState()
    ctx.addPath(keyPath)
    ctx.setStrokeColor(makeCGColor(hex: 0xFFFFFF, alpha: accented ? 0.72 : 0.66))
    ctx.setLineWidth(max(1.5, rect.height * 0.04))
    ctx.strokePath()
    ctx.restoreGState()

    if let glyph, glyphSize > 0 {
        let font = NSFont.systemFont(ofSize: glyphSize, weight: .semibold)
        let color = accented ? NSColor(red: 0.01, green: 0.24, blue: 0.16, alpha: 0.92) : NSColor(red: 0.07, green: 0.14, blue: 0.28, alpha: 0.85)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
        ]
        let nsString = NSString(string: glyph)
        let textSize = nsString.size(withAttributes: attrs)
        let drawPoint = CGPoint(
            x: rect.midX - textSize.width / 2,
            y: rect.midY - textSize.height / 2 + rect.height * 0.015
        )
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        nsString.draw(at: drawPoint, withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
    }
}

func renderIconImage(pixelSize: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
        fatalError("Unable to create graphics context")
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext
    let s = CGFloat(pixelSize) / 1024.0
    ctx.scaleBy(x: s, y: s)
    ctx.setShouldAntialias(true)
    ctx.setAllowsAntialiasing(true)

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squirclePath = NSBezierPath(roundedRect: squircleRect, xRadius: 186, yRadius: 186).cgPathCompat

    // Ambient icon drop shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: makeCGColor(hex: 0x020617, alpha: 0.42))
    ctx.addPath(squirclePath)
    ctx.setFillColor(makeCGColor(hex: 0x0F172A, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Background rich Liquid Glass backdrop inside squircle.
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    let bgGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            makeCGColor(hex: 0x1E3A8A),
            makeCGColor(hex: 0x172554),
            makeCGColor(hex: 0x0B1120),
        ] as CFArray,
        locations: [0.0, 0.52, 1.0]
    )!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 140, y: 924),
        end: CGPoint(x: 884, y: 100),
        options: []
    )

    // Luminous top-left cyan-teal radial glow.
    let cyanGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            makeCGColor(hex: 0x22D3EE, alpha: 0.58),
            makeCGColor(hex: 0x06B6D4, alpha: 0.18),
            makeCGColor(hex: 0x06B6D4, alpha: 0.0),
        ] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    ctx.drawRadialGradient(
        cyanGlow,
        startCenter: CGPoint(x: 280, y: 780),
        startRadius: 0,
        endCenter: CGPoint(x: 280, y: 780),
        endRadius: 560,
        options: [.drawsBeforeStartLocation]
    )

    // Soft emerald-indigo lower-right depth bounce.
    let emeraldGlow = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            makeCGColor(hex: 0x10B981, alpha: 0.36),
            makeCGColor(hex: 0x3B82F6, alpha: 0.12),
            makeCGColor(hex: 0x0F172A, alpha: 0.0),
        ] as CFArray,
        locations: [0.0, 0.5, 1.0]
    )!
    ctx.drawRadialGradient(
        emeraldGlow,
        startCenter: CGPoint(x: 780, y: 240),
        startRadius: 0,
        endCenter: CGPoint(x: 780, y: 240),
        endRadius: 480,
        options: [.drawsBeforeStartLocation]
    )

    // Subtle specular glass sweep across upper curve.
    let sweepRect = CGRect(x: 60, y: 540, width: 904, height: 420)
    ctx.saveGState()
    ctx.addEllipse(in: sweepRect)
    ctx.clip()
    let sweepGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [makeCGColor(hex: 0xFFFFFF, alpha: 0.18), makeCGColor(hex: 0xFFFFFF, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawLinearGradient(
        sweepGrad,
        start: CGPoint(x: 512, y: 924),
        end: CGPoint(x: 512, y: 540),
        options: []
    )
    ctx.restoreGState()

    // Centered Liquid Glass Shield.
    let shieldRect = CGRect(x: 214, y: 196, width: 596, height: 642)
    let outerShield = shieldPath(in: shieldRect)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -22), blur: 42, color: makeCGColor(hex: 0x020617, alpha: 0.52))
    ctx.addPath(outerShield)
    ctx.setFillColor(makeCGColor(hex: 0xFFFFFF, alpha: 0.14))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(outerShield)
    ctx.clip()
    let shieldGlassGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            makeCGColor(hex: 0xFFFFFF, alpha: 0.34),
            makeCGColor(hex: 0xBAE6FD, alpha: 0.16),
            makeCGColor(hex: 0x0EA5E9, alpha: 0.10),
        ] as CFArray,
        locations: [0.0, 0.45, 1.0]
    )!
    ctx.drawLinearGradient(
        shieldGlassGrad,
        start: CGPoint(x: shieldRect.minX, y: shieldRect.maxY),
        end: CGPoint(x: shieldRect.maxX, y: shieldRect.minY),
        options: []
    )

    // Subtle inner diagonal glass light refraction.
    let refGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [makeCGColor(hex: 0xFFFFFF, alpha: 0.24), makeCGColor(hex: 0xFFFFFF, alpha: 0.0)] as CFArray,
        locations: [0.0, 1.0]
    )!
    ctx.drawRadialGradient(
        refGrad,
        startCenter: CGPoint(x: 340, y: 740),
        startRadius: 0,
        endCenter: CGPoint(x: 340, y: 740),
        endRadius: 360,
        options: [.drawsBeforeStartLocation]
    )
    ctx.restoreGState()

    // Specular beveled edge on shield.
    ctx.saveGState()
    ctx.addPath(outerShield)
    ctx.setLineWidth(10)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let edgeGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            makeCGColor(hex: 0xFFFFFF, alpha: 0.80),
            makeCGColor(hex: 0x7DD3FC, alpha: 0.36),
            makeCGColor(hex: 0xFFFFFF, alpha: 0.12),
            makeCGColor(hex: 0x67E8F9, alpha: 0.42),
        ] as CFArray,
        locations: [0.0, 0.35, 0.72, 1.0]
    )!
    ctx.drawLinearGradient(
        edgeGrad,
        start: CGPoint(x: shieldRect.minX, y: shieldRect.maxY),
        end: CGPoint(x: shieldRect.maxX, y: shieldRect.minY),
        options: []
    )
    ctx.restoreGState()

    // Integrated 3D Glass Keyboard Keycap Cluster inside the shield.
    let keySize: CGFloat = 104
    let keyGap: CGFloat = 24
    let topRowY: CGFloat = 516
    let rowTotalW = keySize * 3 + keyGap * 2
    let rowStartX = 512 - rowTotalW / 2

    drawGlassKeycap(
        ctx: ctx,
        rect: CGRect(x: rowStartX, y: topRowY, width: keySize, height: keySize),
        radius: 24,
        accented: false,
        glyph: "A",
        glyphSize: 48
    )
    drawGlassKeycap(
        ctx: ctx,
        rect: CGRect(x: rowStartX + keySize + keyGap, y: topRowY + 12, width: keySize, height: keySize),
        radius: 24,
        accented: true,
        glyph: "W",
        glyphSize: 48
    )
    drawGlassKeycap(
        ctx: ctx,
        rect: CGRect(x: rowStartX + (keySize + keyGap) * 2, y: topRowY, width: keySize, height: keySize),
        radius: 24,
        accented: false,
        glyph: "D",
        glyphSize: 48
    )

    // Wide luminous glass spacebar / Command keycap underneath.
    let spaceW: CGFloat = 316
    let spaceH: CGFloat = 90
    drawGlassKeycap(
        ctx: ctx,
        rect: CGRect(x: 512 - spaceW / 2, y: 388, width: spaceW, height: spaceH),
        radius: 26,
        accented: false,
        glyph: "⌘",
        glyphSize: 44
    )

    ctx.restoreGState()

    // Fine luminous outer glass rim around the squircle.
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.setLineWidth(5)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    let rimGrad = CGGradient(
        colorsSpace: colorSpace,
        colors: [
            makeCGColor(hex: 0xFFFFFF, alpha: 0.56),
            makeCGColor(hex: 0x38BDF8, alpha: 0.24),
            makeCGColor(hex: 0xFFFFFF, alpha: 0.14),
            makeCGColor(hex: 0x34D399, alpha: 0.30),
        ] as CFArray,
        locations: [0.0, 0.35, 0.72, 1.0]
    )!
    ctx.drawLinearGradient(
        rimGrad,
        start: CGPoint(x: squircleRect.minX, y: squircleRect.maxY),
        end: CGPoint(x: squircleRect.maxX, y: squircleRect.minY),
        options: []
    )
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

extension NSBezierPath {
    var cgPathCompat: CGPath {
        if #available(macOS 14.0, *) {
            return self.cgPath
        }
        let path = CGMutablePath()
        var points = [NSPoint](repeating: .zero, count: 3)
        for i in 0..<elementCount {
            switch element(at: i, associatedPoints: &points) {
            case .moveTo:
                path.move(to: points[0])
            case .lineTo:
                path.addLine(to: points[0])
            case .curveTo, .cubicCurveTo:
                path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case .quadraticCurveTo:
                path.addQuadCurve(to: points[1], control: points[0])
            case .closePath:
                path.closeSubpath()
            @unknown default:
                break
            }
        }
        return path
    }
}

let fm = FileManager.default
let tempRoot = fm.temporaryDirectory.appendingPathComponent("GameKeyGuardIcon-\(UUID().uuidString)")
let iconsetURL = tempRoot.appendingPathComponent("AppIcon.iconset")
try fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: tempRoot) }

let iconSizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

var renderedCache: [Int: Data] = [:]
for (filename, px) in iconSizes {
    let pngData: Data
    if let cached = renderedCache[px] {
        pngData = cached
    } else {
        let rep = renderIconImage(pixelSize: px)
        guard let encoded = rep.representation(using: .png, properties: [:]) else {
            fatalError("Failed to encode PNG for size \(px)")
        }
        renderedCache[px] = encoded
        pngData = encoded
    }
    try pngData.write(to: iconsetURL.appendingPathComponent(filename))
}

if let previewPNGPath, let masterPNG = renderedCache[1024] {
    let previewURL = URL(fileURLWithPath: previewPNGPath)
    try fm.createDirectory(at: previewURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try masterPNG.write(to: previewURL)
}

let outputURL = URL(fileURLWithPath: outputICNSPath)
try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    fputs("error: iconutil failed with status \(iconutil.terminationStatus)\n", stderr)
    exit(iconutil.terminationStatus)
}
print("Generated \(outputURL.path)")
