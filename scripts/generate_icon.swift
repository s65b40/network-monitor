import AppKit
import Foundation

private struct IconSpec {
    let filename: String
    let pixels: CGFloat
}

private let specs = [
    IconSpec(filename: "icon_16x16.png", pixels: 16),
    IconSpec(filename: "icon_16x16@2x.png", pixels: 32),
    IconSpec(filename: "icon_32x32.png", pixels: 32),
    IconSpec(filename: "icon_32x32@2x.png", pixels: 64),
    IconSpec(filename: "icon_128x128.png", pixels: 128),
    IconSpec(filename: "icon_128x128@2x.png", pixels: 256),
    IconSpec(filename: "icon_256x256.png", pixels: 256),
    IconSpec(filename: "icon_256x256@2x.png", pixels: 512),
    IconSpec(filename: "icon_512x512.png", pixels: 512),
    IconSpec(filename: "icon_512x512@2x.png", pixels: 1024)
]

private func drawArrow(from start: CGPoint, to end: CGPoint, color: NSColor, lineWidth: CGFloat) {
    let path = NSBezierPath()
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.lineWidth = lineWidth
    path.move(to: start)
    path.line(to: end)

    let angle = atan2(end.y - start.y, end.x - start.x)
    let headLength = max(lineWidth * 3.4, 4)
    let wingAngle = CGFloat.pi * 0.78

    let pointA = CGPoint(
        x: end.x + cos(angle + wingAngle) * headLength,
        y: end.y + sin(angle + wingAngle) * headLength
    )
    let pointB = CGPoint(
        x: end.x + cos(angle - wingAngle) * headLength,
        y: end.y + sin(angle - wingAngle) * headLength
    )

    path.move(to: pointA)
    path.line(to: end)
    path.line(to: pointB)

    color.setStroke()
    path.stroke()
}

private func drawWave(in rect: NSRect, color: NSColor, lineWidth: CGFloat) {
    let path = NSBezierPath()
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.lineWidth = lineWidth
    path.move(to: CGPoint(x: rect.minX, y: rect.midY))
    path.curve(
        to: CGPoint(x: rect.maxX, y: rect.midY),
        controlPoint1: CGPoint(x: rect.minX + rect.width * 0.24, y: rect.maxY),
        controlPoint2: CGPoint(x: rect.minX + rect.width * 0.76, y: rect.minY)
    )

    color.setStroke()
    path.stroke()
}

private func makeIcon(pixels: Int) -> NSBitmapImageRep {
    let size = CGFloat(pixels)
    let rep = NSBitmapImageRep(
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
    )!
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.cgContext.setAllowsAntialiasing(true)
    NSGraphicsContext.current?.cgContext.setShouldAntialias(true)

    let rect = NSRect(x: 0, y: 0, width: size, height: size)
    NSColor.clear.setFill()
    rect.fill()

    let inset = size * 0.05
    let backgroundRect = rect.insetBy(dx: inset, dy: inset)
    let background = NSBezierPath(
        roundedRect: backgroundRect,
        xRadius: size * 0.21,
        yRadius: size * 0.21
    )

    NSGradient(
        starting: NSColor(calibratedRed: 0.03, green: 0.42, blue: 0.46, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.08, green: 0.20, blue: 0.58, alpha: 1.0)
    )?.draw(in: background, angle: 35)

    NSColor.black.withAlphaComponent(0.14).setFill()
    NSBezierPath(
        roundedRect: backgroundRect.offsetBy(dx: 0, dy: -size * 0.018),
        xRadius: size * 0.21,
        yRadius: size * 0.21
    ).fill()

    NSGradient(
        starting: NSColor(calibratedRed: 0.03, green: 0.42, blue: 0.46, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.08, green: 0.20, blue: 0.58, alpha: 1.0)
    )?.draw(in: background, angle: 35)

    let waveRect = backgroundRect.insetBy(dx: size * 0.17, dy: size * 0.28)
    drawWave(
        in: waveRect,
        color: NSColor.white.withAlphaComponent(0.95),
        lineWidth: size * 0.062
    )

    drawArrow(
        from: CGPoint(x: size * 0.29, y: size * 0.66),
        to: CGPoint(x: size * 0.74, y: size * 0.66),
        color: NSColor(calibratedRed: 0.73, green: 0.95, blue: 1.0, alpha: 1.0),
        lineWidth: size * 0.052
    )

    drawArrow(
        from: CGPoint(x: size * 0.71, y: size * 0.34),
        to: CGPoint(x: size * 0.26, y: size * 0.34),
        color: NSColor(calibratedRed: 0.96, green: 1.0, blue: 0.75, alpha: 1.0),
        lineWidth: size * 0.052
    )

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

private func writePNG(_ bitmap: NSBitmapImageRep, to url: URL) throws {
    guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }

    try pngData.write(to: url)
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Resources/AppIcon.iconset")
let fileManager = FileManager.default

try? fileManager.removeItem(at: outputURL)
try fileManager.createDirectory(at: outputURL, withIntermediateDirectories: true)

for spec in specs {
    let bitmap = makeIcon(pixels: Int(spec.pixels))
    try writePNG(bitmap, to: outputURL.appendingPathComponent(spec.filename))
}
