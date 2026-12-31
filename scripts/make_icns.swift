import AppKit

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: swift make_icns.swift <source_image> <output_iconset_dir> [preview_png_path]\n", stderr)
    exit(1)
}

let sourcePath = CommandLine.arguments[1]
let outputDir = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
let previewPath: String? = CommandLine.arguments.count >= 4 ? CommandLine.arguments[3] : nil

guard let sourceImage = NSImage(contentsOfFile: sourcePath),
      let cgSource = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load source image: \(sourcePath)\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

/// Approximates Apple's macOS continuous squircle (superellipse n ≈ 4.6).
func macOSSquirclePath(in rect: CGRect) -> CGPath {
    let path = CGMutablePath()
    let cx = rect.midX
    let cy = rect.midY
    let a = rect.width / 2.0
    let b = rect.height / 2.0
    let n = 4.6
    let steps = 256

    for i in 0...steps {
        let theta = (Double(i) / Double(steps)) * 2.0 * Double.pi
        let cosT = cos(theta)
        let sinT = sin(theta)
        let x = cx + a * CGFloat(copysign(pow(abs(cosT), 2.0 / n), cosT))
        let y = cy + b * CGFloat(copysign(pow(abs(sinT), 2.0 / n), sinT))
        if i == 0 {
            path.move(to: CGPoint(x: x, y: y))
        } else {
            path.addLine(to: CGPoint(x: x, y: y))
        }
    }
    path.closeSubpath()
    return path
}

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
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
    cg.interpolationQuality = .high

    // Standard macOS Big Sur / Sequoia icon safe inset (~9.7%)
    let inset = size * 0.097
    let iconRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let squircle = macOSSquirclePath(in: iconRect)

    // Subtle macOS native ambient shadow behind the squircle
    cg.saveGState()
    cg.setShadow(
        offset: CGSize(width: 0, height: -size * 0.016),
        blur: size * 0.032,
        color: NSColor(white: 0.0, alpha: 0.28).cgColor
    )
    cg.addPath(squircle)
    cg.setFillColor(NSColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 1.0).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle and draw source artwork
    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()
    cg.draw(cgSource, in: iconRect)

    // Subtle translucent top specular rim for tactile macOS polish
    cg.addPath(squircle)
    cg.setStrokeColor(NSColor(white: 1.0, alpha: 0.16).cgColor)
    cg.setLineWidth(max(1.0, size * 0.008))
    cg.strokePath()
    cg.restoreGState()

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
    guard let data = renderIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: outputDir.appendingPathComponent(filename))
}

if let previewPath, let previewData = renderIcon(pixelSize: 512) {
    try previewData.write(to: URL(fileURLWithPath: previewPath))
    print("Wrote README icon preview to \(previewPath)")
}

print("Generated macOS iconset in \(outputDir.path)")
