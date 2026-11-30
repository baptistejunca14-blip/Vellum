// Draws Vellum's app icon (three fanned sheets on a warm gradient) into an .iconset folder.
// Usage: swift scripts/make-icon.swift build/AppIcon.iconset
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func render(_ px: Int) -> Data? {
    let s = CGFloat(px)
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                     samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // macOS squircle-ish tile with margin
    let inset = s * 0.1
    let tile = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
    NSGradient(colors: [NSColor(srgbRed: 0.99, green: 0.86, blue: 0.80, alpha: 1),
                        NSColor(srgbRed: 0.80, green: 0.74, blue: 0.98, alpha: 1)])?.draw(in: tilePath, angle: -60)

    func sheet(angle: CGFloat, colors: [NSColor], dx: CGFloat) {
        let w = tile.width * 0.42, h = tile.width * 0.55
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.saveGState()
        ctx.translateBy(x: tile.midX + dx, y: tile.minY + tile.height * 0.18)
        ctx.rotate(by: angle * .pi / 180)
        let rect = NSRect(x: -w / 2, y: 0, width: w, height: h)
        let path = NSBezierPath(roundedRect: rect, xRadius: w * 0.1, yRadius: w * 0.1)
        let shadow = NSShadow()
        shadow.shadowBlurRadius = s * 0.03
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.set()
        NSGradient(colors: colors)?.draw(in: path, angle: -70)
        ctx.restoreGState()
    }
    sheet(angle: 16, colors: [NSColor(srgbRed: 0.62, green: 0.55, blue: 0.95, alpha: 1), NSColor(srgbRed: 0.45, green: 0.66, blue: 0.98, alpha: 1)], dx: -tile.width * 0.08)
    sheet(angle: -14, colors: [NSColor(srgbRed: 0.98, green: 0.62, blue: 0.55, alpha: 1), NSColor(srgbRed: 0.96, green: 0.45, blue: 0.62, alpha: 1)], dx: tile.width * 0.08)
    sheet(angle: 0, colors: [.white, NSColor(white: 0.93, alpha: 1)], dx: 0)

    // A serif "V" on the front sheet
    let font = NSFont(name: "NewYork-Semibold", size: tile.width * 0.26) ?? NSFont.systemFont(ofSize: tile.width * 0.26, weight: .semibold)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(srgbRed: 0.25, green: 0.22, blue: 0.40, alpha: 1)]
    let v = NSAttributedString(string: "V", attributes: attrs)
    let size = v.size()
    v.draw(at: NSPoint(x: tile.midX - size.width / 2, y: tile.minY + tile.height * 0.18 + tile.width * 0.55 * 0.32))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        if let data = render(base * scale) { try? data.write(to: output.appendingPathComponent(name)) }
    }
}
print("Wrote \(output.path)")
