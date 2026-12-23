// Draws the app icon: one beam enters a prism and leaves as five.
// Run: swift Scripts/make-icon.swift Resources/Assets.xcassets/AppIcon.appiconset
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func draw(_ pixels: Int) -> Data {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    c.addPath(tile); c.setFillColor(color(0x141833)); c.fillPath()
    c.restoreGState()
    c.addPath(tile); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0x2B3270), color(0x0C0E1F)] as CFArray, locations: [0, 1])!,
                         start: CGPoint(x: 300, y: 924), end: CGPoint(x: 720, y: 100), options: [])
    c.drawRadialGradient(CGGradient(colorsSpace: space, colors: [color(0x7C8CFF, 0.45), color(0x7C8CFF, 0)] as CFArray, locations: [0, 1])!,
                         startCenter: CGPoint(x: 500, y: 520), startRadius: 0, endCenter: CGPoint(x: 500, y: 520), endRadius: 430, options: [])
    // Small sizes need heavier lines and fewer details.
    let isSmall = pixels <= 32
    let rays: [UInt32] = isSmall ? [0xFF6B6B, 0x4CD4A9, 0x4C9DFF] : [0xFF6B6B, 0xFFB347, 0x4CD4A9, 0x4C9DFF, 0xA66BFF]
    let from = CGPoint(x: 560, y: 530)
    for (i, ray) in rays.enumerated() {
        let spread = isSmall ? 230.0 : 128.0
        let y = 530 + spread * (Double(rays.count - 1) / 2 - Double(i)) - 20
        let half = isSmall ? 62.0 : 40.0
        let path = CGMutablePath()
        path.move(to: from); path.addLine(to: CGPoint(x: 980, y: y + half)); path.addLine(to: CGPoint(x: 980, y: y - half)); path.closeSubpath()
        c.saveGState(); c.addPath(path); c.clip()
        c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(ray, 0.55), color(ray)] as CFArray, locations: [0, 1])!,
                             start: from, end: CGPoint(x: 924, y: y), options: .drawsAfterEndLocation)
        c.restoreGState()
    }
    c.setStrokeColor(color(0xFFFFFF)); c.setLineCap(.round); c.setLineWidth(isSmall ? 60 : 30)
    c.move(to: CGPoint(x: 60, y: 430)); c.addLine(to: CGPoint(x: 430, y: 530)); c.strokePath()
    let prism = CGMutablePath()
    prism.move(to: CGPoint(x: 500, y: 760)); prism.addLine(to: CGPoint(x: 716, y: 372)); prism.addLine(to: CGPoint(x: 284, y: 372)); prism.closeSubpath()
    let rounded = prism.copy(strokingWithWidth: 56, lineCap: .round, lineJoin: .round, miterLimit: 10).union(prism)
    c.saveGState(); c.addPath(rounded); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.96), color(0xB9C4FF, 0.62)] as CFArray, locations: [0, 1])!,
                         start: CGPoint(x: 440, y: 790), end: CGPoint(x: 600, y: 340), options: [])
    c.restoreGState()
    c.addPath(rounded); c.setStrokeColor(color(0xFFFFFF, 0.9)); c.setLineWidth(isSmall ? 20 : 7); c.strokePath()
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon-\(size)@\(scale)x.png"
        try draw(size * scale).write(to: folder.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
    }
}
try JSONSerialization.data(withJSONObject: ["images": images, "info": ["author": "xcode", "version": 1]], options: [.prettyPrinted, .sortedKeys])
    .write(to: folder.appendingPathComponent("Contents.json"))
