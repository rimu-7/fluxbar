// Renders Resources/AppIcon.icns, Resources/AppIcon.png, and browser extension PNG icons.
// Usage: swift scripts/make-icon.swift Resources/AppIcon.icns
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon-\(getpid()).iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let cg = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px)

    // Apple's icon grid: 824/1024 body with ~185/1024 corner radius.
    let inset = s * 100 / 1024
    let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let cornerRadius = s * 185 / 1024
    let path = NSBezierPath(roundedRect: body, xRadius: cornerRadius, yRadius: cornerRadius)

    // Drop shadow
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.36)
    shadow.shadowBlurRadius = s * 0.032
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.015)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor.black.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Deep obsidian-midnight background gradient
    NSGradient(colors: [
        NSColor(calibratedRed: 0.11, green: 0.14, blue: 0.21, alpha: 1),
        NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.09, alpha: 1)
    ])!.draw(in: path, angle: -90)

    // Clip interior for ambient glow and notch elements
    cg.saveGState()
    path.addClip()

    // Subtle top ambient mint-cyan glow
    let glowColors = [
        NSColor(calibratedRed: 0.20, green: 0.92, blue: 0.76, alpha: 0.28).cgColor,
        NSColor(calibratedRed: 0.34, green: 0.56, blue: 1.00, alpha: 0.10).cgColor,
        NSColor.clear.cgColor
    ] as CFArray
    if let space = CGColorSpace(name: CGColorSpace.sRGB),
       let gradient = CGGradient(colorsSpace: space, colors: glowColors, locations: [0.0, 0.45, 1.0]) {
        let center = CGPoint(x: s * 0.5, y: body.maxY - s * 0.10)
        cg.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: s * 0.55, options: [])
    }

    // Top notch silhouette bar (anchored to top of icon body)
    let notchW = body.width * 0.58
    let notchH = body.height * 0.18
    let notchRect = NSRect(x: body.midX - notchW / 2, y: body.maxY - notchH, width: notchW, height: notchH + s * 0.02)
    let notchPath = NSBezierPath(roundedRect: notchRect, xRadius: s * 0.055, yRadius: s * 0.055)
    NSColor(calibratedRed: 0.02, green: 0.025, blue: 0.035, alpha: 1).setFill()
    notchPath.fill()
    NSColor.white.withAlphaComponent(0.16).setStroke()
    notchPath.lineWidth = max(1, s * 0.006)
    notchPath.stroke()

    // Camera dot + live indicator inside notch
    let camSize = s * 0.042
    let camRect = NSRect(x: body.midX - camSize / 2, y: body.maxY - notchH * 0.55 - camSize / 2, width: camSize, height: camSize)
    NSColor(calibratedRed: 0.16, green: 0.22, blue: 0.34, alpha: 1).setFill()
    NSBezierPath(ovalIn: camRect).fill()

    let dotSize = s * 0.028
    let dotRect = NSRect(x: notchRect.maxX - s * 0.065, y: body.maxY - notchH * 0.55 - dotSize / 2, width: dotSize, height: dotSize)
    NSColor(calibratedRed: 0.22, green: 0.92, blue: 0.72, alpha: 1).setFill()
    NSBezierPath(ovalIn: dotRect).fill()

    // Centerpiece: luminous Liquid Glass notch panel card
    let cardW = body.width * 0.68
    let cardH = body.height * 0.38
    let cardRect = NSRect(x: body.midX - cardW / 2, y: body.minY + body.height * 0.20, width: cardW, height: cardH)
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: s * 0.075, yRadius: s * 0.075)
    NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.14),
        NSColor.white.withAlphaComponent(0.05)
    ])!.draw(in: cardPath, angle: -90)
    NSColor.white.withAlphaComponent(0.24).setStroke()
    cardPath.lineWidth = max(1, s * 0.008)
    cardPath.stroke()

    // Colorful waveform / media-progress bars inside the glass card
    let barColors: [NSColor] = [
        NSColor(calibratedRed: 0.22, green: 0.92, blue: 0.72, alpha: 1),
        NSColor(calibratedRed: 0.24, green: 0.80, blue: 0.98, alpha: 1),
        NSColor(calibratedRed: 0.56, green: 0.48, blue: 1.00, alpha: 1),
        NSColor(calibratedRed: 0.96, green: 0.36, blue: 0.64, alpha: 1),
        NSColor(calibratedRed: 1.00, green: 0.62, blue: 0.26, alpha: 1)
    ]
    let barHeights: [CGFloat] = [0.36, 0.66, 0.84, 0.58, 0.38]
    let barW = cardW * 0.085
    let barSpacing = cardW * 0.068
    let totalBarsW = CGFloat(barColors.count) * barW + CGFloat(barColors.count - 1) * barSpacing
    let startX = cardRect.midX - totalBarsW / 2
    for (idx, color) in barColors.enumerated() {
        let bh = cardH * 0.56 * barHeights[idx]
        let bx = startX + CGFloat(idx) * (barW + barSpacing)
        let by = cardRect.midY - bh / 2
        let barPath = NSBezierPath(roundedRect: NSRect(x: bx, y: by, width: barW, height: bh), xRadius: barW / 2, yRadius: barW / 2)
        color.setFill()
        barPath.fill()
    }

    cg.restoreGState()

    // Crisp outer specular border on squircle
    NSColor.white.withAlphaComponent(0.18).setStroke()
    path.lineWidth = max(1, s * 0.008)
    path.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! render(1024).write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))
try! render(48).write(to: URL(fileURLWithPath: "Resources/BrowserMedia/chromium/icon-48.png"))
try! render(128).write(to: URL(fileURLWithPath: "Resources/BrowserMedia/chromium/icon-128.png"))

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out]
try! p.run()
p.waitUntilExit()
try? fm.removeItem(at: iconset)
print(p.terminationStatus == 0 ? "Wrote \(out) + AppIcon.png + Chromium icons" : "iconutil failed")
exit(p.terminationStatus)
