import AppKit
// OpenSignBridge app icon: tracked points become a line of text, under a bridge.
// Regenerate: swiftc -O Resources/icon/make-icon.swift -o /tmp/make-icon && /tmp/make-icon Resources/icon/AppIcon-1024.png,
// then build AppIcon.icns from it with sips + iconutil (16–512 px, @1x and @2x).
let out = CommandLine.arguments[1]
let N: CGFloat = 1024
func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(N), height: Int(N), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.translateBy(x: 0, y: N); ctx.scaleBy(x: 1, y: -1)   // top-left origin

// macOS icon body: 824 square, centred, continuous-ish corners, soft drop shadow.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: c(0x000000, 0.35))
ctx.addPath(shape); ctx.setFillColor(c(0x102A43)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(shape); ctx.clip()
let grad = CGGradient(colorsSpace: cs, colors: [c(0x1B3D61), c(0x0B2034)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])

let baseY: CGFloat = 592
// Bridge: a thin arc spanning from the first point to the end of the line.
ctx.setStrokeColor(c(0x9FB3C8, 0.9)); ctx.setLineWidth(28); ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: 236, y: baseY - 70))
ctx.addQuadCurve(to: CGPoint(x: 788, y: baseY - 70), control: CGPoint(x: 512, y: 210))
ctx.strokePath()

// Points, growing, then the solid line they become.
let dots: [(x: CGFloat, r: CGFloat, color: UInt32)] = [(258, 26, 0x9FB3C8), (346, 33, 0x9FB3C8), (446, 40, 0xF0B429)]
for d in dots {
    ctx.setFillColor(c(d.color)); ctx.fillEllipse(in: CGRect(x: d.x - d.r, y: baseY - d.r, width: 2 * d.r, height: 2 * d.r))
}
ctx.setStrokeColor(c(0xF0B429)); ctx.setLineWidth(84); ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: 572, y: baseY)); ctx.addLine(to: CGPoint(x: 766, y: baseY)); ctx.strokePath()
ctx.restoreGState()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote", out)
