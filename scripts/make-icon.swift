// Draws Peel's app icon and writes every size macOS needs.
//
// Usage: swift scripts/make-icon.swift <output folder>
//
// A minimal mark: a flat tangerine tile with a bold sound wave, and one corner
// peeled back to show a pale backing.
//
// The artwork is full-bleed: an opaque square with no margin or shadow. Since macOS 26
// the system draws the rounded shape and shadow itself, and puts artwork that brings
// its own margin and shape into a grey frame.
import AppKit

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let tileTop = rgb(0xFF8A3D)
let tileBottom = rgb(0xFF5A2C)
let flapNear = rgb(0xF6C9A4)   // the back of the peel, in the fold's shade
let flapFar = rgb(0xFFEEDF)    // ...and catching light at the tip
let mark = NSColor.white
let backing = rgb(0xFFF3E8)   // what the peel reveals

/// The design is drawn on Apple's grid (an 824 pt body on a 1024 pt canvas), then scaled so the body fills the image.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)

/// Size of the peeled corner, measured along the top and right edges.
let fold: CGFloat = 270  // the system's rounded mask hides part of the corner

func drawIcon(small: Bool) {
    // The fold line runs from (right - fold, top) to (right, top + fold).
    let a = NSPoint(x: body.maxX - fold, y: body.minY)
    let b = NSPoint(x: body.maxX, y: body.minY + fold)
    // Everything below-left of the fold line stays; the corner beyond it is peeled away.
    let keep = NSBezierPath()
    keep.move(to: NSPoint(x: a.x - 4000, y: a.y - 4000))
    keep.line(to: NSPoint(x: a.x + 4000, y: a.y + 4000))
    keep.line(to: NSPoint(x: -4000, y: 4000))
    keep.close()

    let tile = NSBezierPath(rect: body)

    // The backing under the peel, then the tile on top of it.
    backing.setFill()
    tile.fill()
    NSGraphicsContext.saveGraphicsState()
    keep.addClip()
    NSGradient(starting: tileTop, ending: tileBottom)!.draw(in: body, angle: 90)
    NSGraphicsContext.restoreGraphicsState()

    drawWave(small: small)

    // The peeled corner, lifting off: shorter than a flat fold, with curved edges, so it reads as a curl.
    let mid = NSPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    let reach = fold / sqrt(2) * 0.82
    let tip = NSPoint(x: mid.x - reach / sqrt(2), y: mid.y + reach / sqrt(2))
    func pulled(_ p: NSPoint, _ q: NSPoint) -> NSPoint {
        // Midpoint of p–q, pulled a little toward the fold's middle: a concave, curling edge.
        let m = NSPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
        return NSPoint(x: m.x + (mid.x - m.x) * 0.35, y: m.y + (mid.y - m.y) * 0.35)
    }
    let curl = NSBezierPath()
    curl.move(to: a)
    curl.line(to: b)
    curl.curve(to: tip, controlPoint1: pulled(b, tip), controlPoint2: pulled(b, tip))
    curl.curve(to: a, controlPoint1: pulled(tip, a), controlPoint2: pulled(tip, a))
    curl.close()

    // Its shadow falls on the tile only.
    NSGraphicsContext.saveGraphicsState()
    keep.addClip()
    tile.addClip()
    let lift = NSShadow()
    lift.shadowColor = NSColor.black.withAlphaComponent(small ? 0.16 : 0.24)
    lift.shadowBlurRadius = small ? 8 : 26
    lift.shadowOffset = NSSize(width: -14, height: -18)
    lift.set()
    flapNear.setFill()
    curl.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    curl.addClip()
    NSGradient(starting: flapNear, ending: flapFar)!.draw(from: mid, to: tip, options: [.drawsAfterEndingLocation])
    NSGraphicsContext.restoreGraphicsState()
}

/// Four bold, rounded bars.
func drawWave(small: Bool) {
    let heights: [CGFloat] = [210, 430, 310, 170]
    let width: CGFloat = small ? 92 : 80
    let gap: CGFloat = small ? 50 : 56
    let total = CGFloat(heights.count) * width + CGFloat(heights.count - 1) * gap
    let startX = body.midX - total / 2
    let centreY = body.midY + 34
    mark.setFill()
    for (i, h) in heights.enumerated() {
        let rect = CGRect(x: startX + CGFloat(i) * (width + gap), y: centreY - h / 2, width: width, height: h)
        NSBezierPath(roundedRect: rect, xRadius: width / 2, yRadius: width / 2).fill()
    }
}

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: pixels, height: pixels)
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let scale = CGFloat(pixels) / body.width
    let transform = NSAffineTransform()
    transform.translateX(by: 0, yBy: CGFloat(pixels))  // flip: y grows downward
    transform.scaleX(by: scale, yBy: -scale)
    transform.translateX(by: -body.minX, yBy: -body.minY)  // the body fills the image
    transform.concat()
    drawIcon(small: pixels <= 64)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

// macOS AppIcon sizes: 16, 32, 128, 256, 512 points at 1x and 2x.
var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try render(pixels: points * scale).write(to: output.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: output.appendingPathComponent("Contents.json"))
print("Wrote \(images.count) icons to \(output.path)")
