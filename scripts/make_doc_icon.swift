import AppKit

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift make_doc_icon.swift <output_iconset_dir> [preview_png_path]\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let previewPath: String? = CommandLine.arguments.count >= 3 ? CommandLine.arguments[2] : nil

try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func renderDocIcon(pixelSize: Int) -> Data? {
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

    // Full-height macOS document sheet matching .docx / .xlsx proportions (~90% height, ~76% width)
    let pageW = s * 0.76
    let pageH = s * 0.89
    let pageX = (s - pageW) / 2.0
    let pageY = s * 0.055
    let pageRect = CGRect(x: pageX, y: pageY, width: pageW, height: pageH)
    let cornerR = max(2.0, s * 0.095)

    let pagePath = NSBezierPath(roundedRect: pageRect, xRadius: cornerR, yRadius: cornerR)

    // Subtle elevation shadow
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -max(0.5, s * 0.015)),
        blur: max(1.0, s * 0.032),
        color: NSColor(white: 0.0, alpha: 0.24).cgColor
    )
    NSColor.white.setFill()
    pagePath.fill()
    cg.restoreGState()

    // Crisp luminous warm-porcelain paper gradient
    cg.saveGState()
    pagePath.addClip()
    let paperGrad = NSGradient(
        starting: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        ending: NSColor(srgbRed: 0.935, green: 0.943, blue: 0.960, alpha: 1.0)
    )
    paperGrad?.draw(in: pageRect, angle: -90)
    cg.restoreGState()

    // Clean hairline border (pops cleanly in both Light & Dark Finder)
    NSColor(srgbRed: 0.55, green: 0.58, blue: 0.65, alpha: 0.34).setStroke()
    pagePath.lineWidth = max(1.0, s * 0.014)
    pagePath.stroke()

    // Royal-indigo bookmark ribbon tucked at top-right of the document sheet
    let ribW = pageW * 0.21
    let ribH = pageH * 0.245
    let ribRight = pageRect.maxX - pageW * 0.11
    let ribLeft = ribRight - ribW
    let ribTop = pageRect.maxY + s * 0.008
    let ribBottom = ribTop - ribH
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
        color: NSColor(srgbRed: 0.12, green: 0.18, blue: 0.45, alpha: 0.28).cgColor
    )
    let ribGrad = NSGradient(
        starting: NSColor(srgbRed: 0.27, green: 0.41, blue: 0.90, alpha: 1.0),
        ending: NSColor(srgbRed: 0.20, green: 0.31, blue: 0.76, alpha: 1.0)
    )
    ribGrad?.draw(in: ribbonPath, angle: -90)
    cg.restoreGState()

    // Crisp vector-drawn geometric "M↓" emblem (optically bolder at tiny sizes for razor sharpness)
    let isTiny = pixelSize <= 32
    let strokeW = isTiny ? max(1.6, s * 0.072) : s * 0.056
    let inkColor = NSColor(srgbRed: 0.11, green: 0.13, blue: 0.19, alpha: 1.0)
    inkColor.setStroke()

    let glyphCenterY = isTiny ? (pageRect.minY + pageH * 0.45) : (pageRect.minY + pageH * 0.50)
    let glyphH = isTiny ? (pageH * 0.34) : (pageH * 0.27)
    let glyphBottom = glyphCenterY - glyphH / 2.0
    let glyphTop = glyphCenterY + glyphH / 2.0

    let mW = pageW * (isTiny ? 0.34 : 0.31)
    let gap = pageW * (isTiny ? 0.11 : 0.10)
    let arrowW = pageW * (isTiny ? 0.22 : 0.20)
    let totalW = mW + gap + arrowW
    let startX = pageRect.midX - totalW / 2.0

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

    // Subtle reading lines below emblem (only at >= 48px so tiny 16px/32px icons stay crystal clear)
    if pixelSize >= 48 {
        let lineH = max(1.5, pageH * 0.036)
        let lineR = lineH / 2.0
        let line1W = totalW
        let line2W = totalW * 0.68
        let line1Y = pageRect.minY + pageH * 0.22
        let line2Y = pageRect.minY + pageH * 0.14

        NSColor(srgbRed: 0.42, green: 0.46, blue: 0.55, alpha: 0.32).setFill()
        NSBezierPath(
            roundedRect: CGRect(x: startX, y: line1Y, width: line1W, height: lineH),
            xRadius: lineR, yRadius: lineR
        ).fill()

        NSColor(srgbRed: 0.42, green: 0.46, blue: 0.55, alpha: 0.22).setFill()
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
    guard let data = renderDocIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: outputDir.appendingPathComponent(filename))
}

if let previewPath, let previewData = renderDocIcon(pixelSize: 512) {
    try previewData.write(to: URL(fileURLWithPath: previewPath))
    print("Wrote doc icon preview to \(previewPath)")
}

print("Generated macOS document iconset in \(outputDir.path)")
