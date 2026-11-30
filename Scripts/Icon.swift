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
        let tile = NSBezierPath(roundedRect: NSRect(x: 8, y: 8, width: 112, height: 112), xRadius: 25, yRadius: 25)
        let top = NSColor(srgbRed: 0.05, green: 0.35, blue: 0.40, alpha: 1)
        let bottom = NSColor(srgbRed: 0.03, green: 0.12, blue: 0.21, alpha: 1)
        NSGradient(starting: bottom, ending: top)!.draw(in: tile, angle: 75)
        let route = NSBezierPath()
        route.move(to: NSPoint(x: 37, y: 39))
        route.line(to: NSPoint(x: 57, y: 59))
        route.line(to: NSPoint(x: 70, y: 59))
        route.line(to: NSPoint(x: 91, y: 84))
        route.move(to: NSPoint(x: 72, y: 84))
        route.line(to: NSPoint(x: 92, y: 85))
        route.line(to: NSPoint(x: 92, y: 65))
        route.lineCapStyle = .round
        route.lineJoinStyle = .round
        route.lineWidth = 8
        NSColor.white.setStroke()
        route.stroke()
        NSColor(srgbRed: 0.45, green: 0.92, blue: 0.76, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 27, y: 29, width: 20, height: 20)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let png = image.representation(using: .png, properties: [:])!
        chunks.append(chunk(types[size]![scale - 1], png))
    }
}
try chunk("icns", chunks).write(to: destination)
