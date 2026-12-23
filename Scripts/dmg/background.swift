// Draws the disk image's background: the app icon splits a beam into five rays that lead to Applications.
// Run: background <output.tiff>
import AppKit

let size = CGSize(width: 660, height: 440)
let app = CGPoint(x: 170, y: 214), applications = CGPoint(x: 490, y: 214)  // Icon centres, from the bottom.
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func gradient(_ colors: [CGColor], _ stops: [CGFloat]? = nil) -> CGGradient { CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)! }
let spectrum: [UInt32] = [0xFF6B6B, 0xFFB347, 0x4CD4A9, 0x4C9DFF, 0xA66BFF]

func text(_ string: String, _ font: NSFont, _ alpha: CGFloat, y: CGFloat) {
    let line = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: NSColor(white: 1, alpha: alpha)])
    line.draw(at: CGPoint(x: (size.width - line.size().width) / 2, y: y))
}

func draw(scale: CGFloat) -> NSBitmapImageRep {
    let c = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.scaleBy(x: scale, y: scale)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    c.drawLinearGradient(gradient([color(0x2A2F6B), color(0x141736), color(0x0B0D1E)], [0, 0.55, 1]),
                         start: CGPoint(x: 120, y: size.height), end: CGPoint(x: 540, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    for (center, tint, radius) in [(app, UInt32(0x7C8CFF), 210.0), (applications, 0xA66BFF, 200.0)] {
        c.drawRadialGradient(gradient([color(tint, 0.42), color(tint, 0)]), startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }

    // The beam coming in.
    c.saveGState()
    c.setLineCap(.round); c.setShadow(offset: .zero, blur: 14 * scale, color: color(0xFFFFFF, 0.8))
    c.setStrokeColor(color(0xFFFFFF, 0.92)); c.setLineWidth(3.5)
    c.move(to: CGPoint(x: -10, y: app.y - 34)); c.addLine(to: CGPoint(x: app.x - 40, y: app.y)); c.strokePath()
    c.restoreGState()

    // Five rays leave the icon, fan out, and straighten into arrows that point at Applications.
    let start = CGPoint(x: app.x + 46, y: app.y), endX = applications.x - 80
    for (index, ray) in spectrum.enumerated() {
        let step = 2 - CGFloat(index)
        let end = CGPoint(x: endX - abs(step) * 7, y: applications.y + step * 23)
        let path = CGMutablePath()
        path.move(to: start)
        path.addCurve(to: end, control1: CGPoint(x: start.x + 66, y: start.y + step * 15), control2: CGPoint(x: end.x - 74, y: end.y))
        let line = path.copy(strokingWithWidth: 5.5, lineCap: .round, lineJoin: .round, miterLimit: 10)
        let arrow = CGMutablePath()
        arrow.move(to: CGPoint(x: end.x - 7, y: end.y + 7)); arrow.addLine(to: end); arrow.addLine(to: CGPoint(x: end.x - 7, y: end.y - 7))
        let shape = line.union(arrow.copy(strokingWithWidth: 5.5, lineCap: .round, lineJoin: .round, miterLimit: 10))
        c.saveGState()
        c.setShadow(offset: .zero, blur: 13 * scale, color: color(ray, 0.85))
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        c.addPath(shape); c.clip()
        c.drawLinearGradient(gradient([color(0xFFFFFF), color(ray), color(ray)], [0, 0.42, 1]), start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.endTransparencyLayer()
        c.restoreGState()
    }

    // Finder writes the names in black or white. This middle tone suits both.
    for (center, width) in [(app, 84.0), (applications, 112.0)] {
        c.addPath(CGPath(roundedRect: CGRect(x: center.x - width / 2, y: center.y - 91, width: width, height: 24), cornerWidth: 12, cornerHeight: 12, transform: nil))
        c.setFillColor(color(0x7076C6)); c.fillPath()
    }

    let rounded = NSFont.systemFont(ofSize: 27, weight: .bold)
    text("One question, every AI", NSFont(descriptor: rounded.fontDescriptor.withDesign(.rounded)!, size: 27)!, 1, y: 366)
    text("Drag AskAll into Applications", .systemFont(ofSize: 14, weight: .medium), 0.72, y: 340)
    text("First launch: System Settings  ›  Privacy & Security  ›  Open Anyway", .systemFont(ofSize: 11.5, weight: .medium), 0.62, y: 36)
    let image = NSBitmapImageRep(cgImage: c.makeImage()!)
    image.size = size
    return image
}

let image = NSImage(size: size)
[1, 2].forEach { image.addRepresentation(draw(scale: $0)) }
try image.tiffRepresentation(using: .lzw, factor: 1)!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
