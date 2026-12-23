#!/usr/bin/env swift
import AppKit
import CoreGraphics

// Renders the 吱吱 application icon into an .iconset directory.
// Usage: swift scripts/make_icon.swift <output.iconset>

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("Usage: make_icon.swift <output.iconset>\n", stderr)
    exit(1)
}
let outputDir = URL(fileURLWithPath: args[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

func chineseFont(size: CGFloat) -> NSFont {
    if let f = NSFontManager.shared.font(withFamily: "Songti SC", traits: .boldFontMask, weight: 12, size: size) {
        return f
    }
    if let f = NSFont(name: "Songti SC", size: size) { return f }
    return NSFont.systemFont(ofSize: size, weight: .bold)
}

func renderIcon(pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.cgContext.setShouldAntialias(true)
    let S = CGFloat(pixels)
    let bounds = CGRect(x: 0, y: 0, width: S, height: S)

    // Clear outside the rounded shape.
    NSColor.clear.setFill()
    bounds.fill()

    let inset = S * 0.040
    let card = bounds.insetBy(dx: inset, dy: inset)
    let radius = card.width * 0.225
    let cardPath = NSBezierPath(roundedRect: card, xRadius: radius, yRadius: radius)

    // Soft drop shadow behind the ink card.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.34)
    shadow.shadowBlurRadius = S * 0.030
    shadow.shadowOffset = CGSize(width: 0, height: -S * 0.014)
    shadow.set()
    NSColor(calibratedRed: 0.09, green: 0.08, blue: 0.07, alpha: 1).setFill()
    cardPath.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Deep warm ink gradient.
    NSGraphicsContext.saveGraphicsState()
    cardPath.addClip()
    let top = NSColor(calibratedRed: 0.205, green: 0.172, blue: 0.145, alpha: 1)
    let bottom = NSColor(calibratedRed: 0.062, green: 0.054, blue: 0.048, alpha: 1)
    NSGradient(starting: bottom, ending: top)?.draw(in: cardPath, angle: 90)
    // Soft warm glow toward the upper-left, echoing the icon's ivory type.
    let glowCenter = NSPoint(x: card.minX + card.width * 0.34, y: card.maxY - card.height * 0.27)
    let glowRadius = card.width * 0.52
    let glowRect = CGRect(x: glowCenter.x - glowRadius, y: glowCenter.y - glowRadius, width: glowRadius * 2, height: glowRadius * 2)
    NSGradient(
        starting: NSColor(calibratedRed: 0.80, green: 0.55, blue: 0.34, alpha: 0.22),
        ending: NSColor(calibratedRed: 0.80, green: 0.55, blue: 0.34, alpha: 0)
    )?.draw(in: NSBezierPath(ovalIn: glowRect), relativeCenterPosition: .zero)
    // Hairline sheen along the top edge.
    let sheen = NSBezierPath()
    sheen.move(to: NSPoint(x: card.minX + radius * 0.8, y: card.maxY - S * 0.012))
    sheen.curve(
        to: NSPoint(x: card.maxX - radius * 0.7, y: card.maxY - S * 0.012),
        controlPoint1: NSPoint(x: card.midX - card.width * 0.2, y: card.maxY + S * 0.004),
        controlPoint2: NSPoint(x: card.midX + card.width * 0.2, y: card.maxY + S * 0.004)
    )
    sheen.lineWidth = max(1, S * 0.006)
    NSColor(calibratedWhite: 1.0, alpha: 0.075).setStroke()
    sheen.stroke()
    NSGraphicsContext.restoreGraphicsState()

    // The character, in warm ivory Songti.
    let glyphFont = chineseFont(size: S * 0.615)
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let glyphShadow = NSShadow()
    glyphShadow.shadowColor = NSColor.black.withAlphaComponent(0.48)
    glyphShadow.shadowBlurRadius = S * 0.035
    glyphShadow.shadowOffset = CGSize(width: 0, height: -S * 0.012)
    let attrs: [NSAttributedString.Key: Any] = [
        .font: glyphFont,
        .foregroundColor: NSColor(calibratedRed: 1.0, green: 0.955, blue: 0.875, alpha: 1),
        .paragraphStyle: paragraph,
        .shadow: glyphShadow,
        .kern: S * 0.004,
    ]
    let glyph = NSAttributedString(string: "吱", attributes: attrs)
    let glyphSize = glyph.size()
    let glyphY = S * 0.505 - glyphSize.height / 2 + S * 0.01
    glyph.draw(at: NSPoint(x: (S - glyphSize.width) / 2, y: glyphY))

    // A small cinnabar-amber mark below the character: the only "interface"
    // element, like the dot of a seal.
    let barWidth = S * 0.135
    let barHeight = max(1.4, S * 0.014)
    let barRect = CGRect(x: (S - barWidth) / 2, y: S * 0.188, width: barWidth, height: barHeight)
    let barPath = NSBezierPath(roundedRect: barRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
    NSColor(calibratedRed: 0.86, green: 0.57, blue: 0.35, alpha: 0.96).setFill()
    barPath.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (fileName, px) in specs {
    guard let data = renderIcon(pixels: px) else {
        fputs("Failed to render \(fileName)\n", stderr)
        exit(1)
    }
    try data.write(to: outputDir.appendingPathComponent(fileName), options: .atomic)
}
print("Iconset written to \(outputDir.path)")
