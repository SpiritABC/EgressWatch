import AppKit

// Render a route from a local node to an upward egress arrow at each icon size.
let destination = URL(fileURLWithPath: CommandLine.arguments[1])
var chunks = Data()
let types = [16: ["icp4", "ic11"], 32: ["icp5", "ic12"], 128: ["ic07", "ic13"],
             256: ["ic08", "ic14"], 512: ["ic09", "ic10"]]
func chunk(_ type: String, _ body: Data) -> Data {
    var header = Data(type.utf8)
    var length = UInt32(body.count + 8).bigEndian
    withUnsafeBytes(of: &length) { header.append(contentsOf: $0) }
    return header + body
}
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(pixels) / 128)
        transform.concat()
        let tile = NSBezierPath(roundedRect: NSRect(x: 12, y: 12, width: 104, height: 104),
                                xRadius: 24, yRadius: 24)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.17)
        shadow.shadowBlurRadius = 3
        shadow.shadowOffset = NSSize(width: 0, height: -2)
        shadow.set()
        NSColor.white.setFill()
        tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        let pearl = NSColor(srgbRed: 0.91, green: 0.93, blue: 0.93, alpha: 1)
        NSGradient(starting: pearl, ending: .white)!.draw(in: tile, angle: 90)

        // An open frame and an outbound arrow remain distinct at menu-icon size.
        let ink = NSColor(srgbRed: 0.13, green: 0.17, blue: 0.18, alpha: 1)
        let frame = NSBezierPath()
        frame.move(to: NSPoint(x: 57, y: 87))
        frame.line(to: NSPoint(x: 48, y: 87))
        frame.curve(to: NSPoint(x: 38, y: 77), controlPoint1: NSPoint(x: 41, y: 87),
                    controlPoint2: NSPoint(x: 38, y: 84))
        frame.line(to: NSPoint(x: 38, y: 49))
        frame.curve(to: NSPoint(x: 48, y: 39), controlPoint1: NSPoint(x: 38, y: 42),
                    controlPoint2: NSPoint(x: 41, y: 39))
        frame.line(to: NSPoint(x: 76, y: 39))
        frame.curve(to: NSPoint(x: 86, y: 49), controlPoint1: NSPoint(x: 83, y: 39),
                    controlPoint2: NSPoint(x: 86, y: 42))
        frame.line(to: NSPoint(x: 86, y: 57))
        frame.lineWidth = 6.5
        frame.lineCapStyle = .round
        ink.setStroke()
        frame.stroke()

        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: 59, y: 60))
        arrow.line(to: NSPoint(x: 87, y: 88))
        arrow.move(to: NSPoint(x: 72, y: 88))
        arrow.line(to: NSPoint(x: 87, y: 88))
        arrow.line(to: NSPoint(x: 87, y: 73))
        arrow.lineWidth = 7
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        arrow.stroke()
        NSColor(srgbRed: 0.10, green: 0.57, blue: 0.39, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 52, y: 53, width: 13, height: 13)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let png = image.representation(using: .png, properties: [:])!
        chunks.append(chunk(types[size]![scale - 1], png))
    }
}
try chunk("icns", chunks).write(to: destination)
