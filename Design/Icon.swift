import AppKit

let dir = URL(fileURLWithPath: "Build/AppIcon.iconset")
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
for n in [16, 32, 128, 256, 512] {
  for r in 1...2 {
    let s = n * r
    let image = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: image)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: Double(s) / 1024, y: Double(s) / 1024)
    let box = NSBezierPath(
      roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840), xRadius: 192, yRadius: 192)
    NSGradient(colors: [
      NSColor(srgbRed: 0.09, green: 0.21, blue: 0.75, alpha: 1),
      NSColor(srgbRed: 0.17, green: 0.43, blue: 1, alpha: 1),
      NSColor(srgbRed: 0.21, green: 0.83, blue: 0.94, alpha: 1),
    ])!.draw(in: box, angle: 60)
    ctx.cgContext.translateBy(x: 512, y: 512)
    ctx.cgContext.rotate(by: -0.33)
    NSColor.white.setFill()
    NSBezierPath(
      roundedRect: NSRect(x: -161, y: -336, width: 322, height: 672), xRadius: 161, yRadius: 161
    ).fill()
    NSColor(srgbRed: 0.12, green: 0.32, blue: 0.9, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: -118, y: 57, width: 236, height: 236)).fill()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: -52, y: 123, width: 104, height: 104)).fill()
    NSColor(srgbRed: 0.12, green: 0.32, blue: 0.9, alpha: 1).setFill()
    for (i, h) in [64, 126, 208, 96, 56].enumerated() {
      NSBezierPath(
        roundedRect: NSRect(x: -105 + i * 45, y: -118 - h / 2, width: 30, height: h), xRadius: 15,
        yRadius: 15
      ).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    try image.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent("icon_\(n)x\(n)" + (r == 1 ? "" : "@2x") + ".png"))
  }
}
