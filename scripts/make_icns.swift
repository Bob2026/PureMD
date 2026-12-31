import AppKit

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift make_icns.swift <output_iconset_dir> [preview_png_path]\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let previewPath: String? = CommandLine.arguments.count >= 3 ? CommandLine.arguments[2] : nil

try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func renderAppIcon(pixelSize: Int) -> Data? {
    let s = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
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
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    // Exact Apple macOS icon grid: 824x824 centered inside 1024x1024 (inset = 100/1024 = 9.766%)
    let inset = s * (100.0 / 1024.0)
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2.0, height: s - inset * 2.0)
    let cornerR = cardRect.width * 0.225
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: cornerR, yRadius: cornerR)

    // Subtle Apple-standard soft shadow behind the white icon card
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -max(0.5, s * 0.012)),
        blur: max(1.0, s * 0.026),
        color: NSColor(white: 0.0, alpha: 0.20).cgColor
    )
    NSColor.white.setFill()
    cardPath.fill()
    cg.restoreGState()

    // Luminous warm-white porcelain gradient filling the entire squircle (zero black border!)
    cg.saveGState()
    cardPath.addClip()

    let bgGrad = NSGradient(
        starting: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        ending: NSColor(srgbRed: 0.935, green: 0.945, blue: 0.965, alpha: 1.0)
    )
    bgGrad?.draw(in: cardRect, angle: -90)

    // Royal-indigo swallowtail bookmark ribbon tucked cleanly at top-right inside the squircle
    let ribW = cardRect.width * 0.175
    let ribH = cardRect.height * 0.265
    let ribRight = cardRect.maxX - cardRect.width * 0.155
    let ribLeft = ribRight - ribW
    let ribTop = cardRect.maxY + s * 0.01
    let ribBottom = cardRect.maxY - ribH
    let notchY = ribBottom + ribH * 0.24

    let ribbonPath = NSBezierPath()
    ribbonPath.move(to: NSPoint(x: ribLeft, y: ribTop))
    ribbonPath.line(to: NSPoint(x: ribRight, y: ribTop))
    ribbonPath.line(to: NSPoint(x: ribRight, y: ribBottom))
    ribbonPath.line(to: NSPoint(x: (ribLeft + ribRight) / 2.0, y: notchY))
    ribbonPath.line(to: NSPoint(x: ribLeft, y: ribBottom))
    ribbonPath.close()

    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -max(0.5, s * 0.008)),
        blur: max(0.8, s * 0.018),
        color: NSColor(srgbRed: 0.12, green: 0.18, blue: 0.48, alpha: 0.26).cgColor
    )
    let ribGrad = NSGradient(
        starting: NSColor(srgbRed: 0.28, green: 0.42, blue: 0.92, alpha: 1.0),
        ending: NSColor(srgbRed: 0.19, green: 0.30, blue: 0.76, alpha: 1.0)
    )
    ribGrad?.draw(in: ribbonPath, angle: -90)
    cg.restoreGState()

    // Crisp hairline inner rim for subtle depth
    NSColor(srgbRed: 0.60, green: 0.63, blue: 0.70, alpha: 0.22).setStroke()
    cardPath.lineWidth = max(1.0, s * 0.010)
    cardPath.stroke()

    cg.restoreGState()

    // Crisp geometric vector "M↓" emblem centered cleanly on the porcelain card
    let isTiny = pixelSize <= 32
    let strokeW = isTiny ? max(1.5, cardRect.width * 0.082) : cardRect.width * 0.064
    let inkColor = NSColor(srgbRed: 0.10, green: 0.12, blue: 0.18, alpha: 1.0)
    inkColor.setStroke()

    let glyphCenterY = isTiny ? (cardRect.minY + cardRect.height * 0.47) : (cardRect.minY + cardRect.height * 0.51)
    let glyphH = cardRect.height * (isTiny ? 0.38 : 0.30)
    let glyphBottom = glyphCenterY - glyphH / 2.0
    let glyphTop = glyphCenterY + glyphH / 2.0

    let mW = cardRect.width * (isTiny ? 0.35 : 0.32)
    let gap = cardRect.width * (isTiny ? 0.10 : 0.095)
    let arrowW = cardRect.width * (isTiny ? 0.22 : 0.20)
    let totalW = mW + gap + arrowW
    let startX = cardRect.midX - totalW / 2.0

    // Letter "M"
    let mPath = NSBezierPath()
    mPath.lineWidth = strokeW
    mPath.lineCapStyle = .round
    mPath.lineJoinStyle = .round
    mPath.move(to: NSPoint(x: startX, y: glyphBottom))
    mPath.line(to: NSPoint(x: startX, y: glyphTop))
    mPath.line(to: NSPoint(x: startX + mW / 2.0, y: glyphBottom + glyphH * 0.30))
    mPath.line(to: NSPoint(x: startX + mW, y: glyphTop))
    mPath.line(to: NSPoint(x: startX + mW, y: glyphBottom))
    mPath.stroke()

    // Downward arrow "↓"
    let arrowCenterX = startX + mW + gap + arrowW / 2.0
    let arrowPath = NSBezierPath()
    arrowPath.lineWidth = strokeW
    arrowPath.lineCapStyle = .round
    arrowPath.lineJoinStyle = .round
    arrowPath.move(to: NSPoint(x: arrowCenterX, y: glyphTop))
    arrowPath.line(to: NSPoint(x: arrowCenterX, y: glyphBottom + strokeW * 0.15))
    arrowPath.move(to: NSPoint(x: arrowCenterX - arrowW * 0.48, y: glyphBottom + glyphH * 0.36))
    arrowPath.line(to: NSPoint(x: arrowCenterX, y: glyphBottom))
    arrowPath.line(to: NSPoint(x: arrowCenterX + arrowW * 0.48, y: glyphBottom + glyphH * 0.36))
    arrowPath.stroke()

    // Two subtle minimal text lines below emblem (at >= 64px)
    if pixelSize >= 64 {
        let lineH = max(2.0, cardRect.height * 0.036)
        let lineR = lineH / 2.0
        let line1W = totalW
        let line2W = totalW * 0.66
        let line1Y = cardRect.minY + cardRect.height * 0.22
        let line2Y = cardRect.minY + cardRect.height * 0.14

        NSColor(srgbRed: 0.42, green: 0.46, blue: 0.55, alpha: 0.30).setFill()
        NSBezierPath(
            roundedRect: CGRect(x: startX, y: line1Y, width: line1W, height: lineH),
            xRadius: lineR, yRadius: lineR
        ).fill()

        NSColor(srgbRed: 0.42, green: 0.46, blue: 0.55, alpha: 0.20).setFill()
        NSBezierPath(
            roundedRect: CGRect(x: startX, y: line2Y, width: line2W, height: lineH),
            xRadius: lineR, yRadius: lineR
        ).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    guard let data = renderAppIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: outputDir.appendingPathComponent(filename))
}

if let previewPath, let previewData = renderAppIcon(pixelSize: 512) {
    try previewData.write(to: URL(fileURLWithPath: previewPath))
    print("Wrote README app icon preview to \(previewPath)")
}

print("Generated macOS app iconset in \(outputDir.path)")
