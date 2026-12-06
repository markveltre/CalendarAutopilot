// Draws Calendar Autopilot's app icon: a calendar page with a coral header and a bold "+",
// on Apple's rounded-square grid.   swift Support/make-icon.swift <output.png>
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let space = CGColorSpaceCreateDeviceRGB()
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: c(0, 0, 0, 0.30))
ctx.addPath(tilePath); ctx.setFillColor(c(1, 1, 1)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath); ctx.clip()
// Warm paper background.
let bg = CGGradient(colorsSpace: space, colors: [c(0.99, 0.98, 0.96), c(0.94, 0.92, 0.88)] as CFArray, locations: nil)!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
// Coral header band.
let coral = c(0.79, 0.39, 0.26)
ctx.setFillColor(coral)
ctx.fill(CGRect(x: 100, y: 704, width: 824, height: 220))
// Two binder rings.
ctx.setFillColor(c(1, 1, 1, 0.9))
for x in [330.0, 694.0] {
    ctx.addPath(CGPath(roundedRect: CGRect(x: x - 22, y: 770, width: 44, height: 110), cornerWidth: 22, cornerHeight: 22, transform: nil))
}
ctx.fillPath()
// Faint day grid.
ctx.setStrokeColor(c(0.12, 0.12, 0.11, 0.08)); ctx.setLineWidth(5)
for i in 1..<4 { let y = 704 - CGFloat(i) * 150; ctx.move(to: CGPoint(x: 160, y: y)); ctx.addLine(to: CGPoint(x: 864, y: y)) }
for i in 1..<4 { let x = 100 + CGFloat(i) * 206; ctx.move(to: CGPoint(x: x, y: 160)); ctx.addLine(to: CGPoint(x: x, y: 660)) }
ctx.strokePath()
// The "+" badge.
let badge = CGRect(x: 352, y: 250, width: 320, height: 320)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 24, color: c(0.79, 0.39, 0.26, 0.45))
ctx.setFillColor(coral); ctx.fillEllipse(in: badge)
ctx.restoreGState()
ctx.setFillColor(c(1, 1, 1))
ctx.addPath(CGPath(roundedRect: CGRect(x: 488, y: 300, width: 48, height: 220), cornerWidth: 24, cornerHeight: 24, transform: nil))
ctx.addPath(CGPath(roundedRect: CGRect(x: 402, y: 386, width: 220, height: 48), cornerWidth: 24, cornerHeight: 24, transform: nil))
ctx.fillPath()
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("Wrote \(out)")
