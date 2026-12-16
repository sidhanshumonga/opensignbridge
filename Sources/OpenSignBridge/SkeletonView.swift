import OSBCore
import SwiftUI

/// Mirrored (selfie-view) hand skeleton with the signing-zone and stop-zone lines, so the signer
/// can see what the camera sees while recording.
struct SkeletonView: View {
    let frame: HandFrame?
    let zoneMinY: Double
    let stopMinY: Double

    private static let bones: [(Joint, Joint)] = [
        (.wrist, .thumbCMC), (.thumbCMC, .thumbMP), (.thumbMP, .thumbIP), (.thumbIP, .thumbTip),
        (.wrist, .indexMCP), (.indexMCP, .indexPIP), (.indexPIP, .indexDIP), (.indexDIP, .indexTip),
        (.wrist, .middleMCP), (.middleMCP, .middlePIP), (.middlePIP, .middleDIP), (.middleDIP, .middleTip),
        (.wrist, .ringMCP), (.ringMCP, .ringPIP), (.ringPIP, .ringDIP), (.ringDIP, .ringTip),
        (.wrist, .littleMCP), (.littleMCP, .littlePIP), (.littlePIP, .littleDIP), (.littleDIP, .littleTip),
        (.indexMCP, .middleMCP), (.middleMCP, .ringMCP), (.ringMCP, .littleMCP),
    ]

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.85)))
            let aspect = frame?.aspect ?? 16.0 / 9.0
            func pt(_ p: CGPoint) -> CGPoint {
                // Mirror x for a selfie view; flip y (Vision origin is bottom-left).
                CGPoint(x: (1 - p.x / aspect) * size.width, y: (1 - p.y) * size.height)
            }
            func hline(_ y: Double, _ color: Color, _ label: String) {
                let yy = (1 - y) * size.height
                var p = Path()
                p.move(to: CGPoint(x: 0, y: yy))
                p.addLine(to: CGPoint(x: size.width, y: yy))
                ctx.stroke(p, with: .color(color.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                ctx.draw(Text(label).font(.system(size: 9)).foregroundStyle(color), at: CGPoint(x: 6, y: yy - 7), anchor: .leading)
            }
            hline(zoneMinY, .green, "signing zone ↑")
            hline(stopMinY, .red, "stop: both open hands above, hold still")

            for hand in frame?.hands ?? [] {
                let color: Color = hand.isOpenPalm ? .orange : .cyan
                var path = Path()
                for (a, b) in Self.bones {
                    if let pa = hand[a], let pb = hand[b] {
                        path.move(to: pt(pa))
                        path.addLine(to: pt(pb))
                    }
                }
                ctx.stroke(path, with: .color(color), lineWidth: 2)
                for p in hand.points.compactMap({ $0 }) {
                    let c = pt(p)
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5, height: 5)), with: .color(.white))
                }
            }
            if let face = frame?.face {
                // Where the ASL model thinks the nose and eyes are: they should sit on the real ones.
                for (p, r) in [(face.nose, 4.0), (face.leftEye, 3.0), (face.rightEye, 3.0)] {
                    let c = pt(p)
                    ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(.yellow))
                }
            }
            if frame == nil {
                ctx.draw(Text("Camera off").foregroundStyle(.secondary), at: CGPoint(x: size.width / 2, y: size.height / 2))
            }
        }
        .aspectRatio(frame?.aspect ?? 16.0 / 9.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
