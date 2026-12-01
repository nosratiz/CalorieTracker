import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Renders the Calorie Tracker app icon: progress ring + flame on the brand gradient.
// Usage: swift render_icon.swift <output-dir>

let size = 1024
let s = CGFloat(size)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func makeContext() -> CGContext {
    guard let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { fatalError("context") }
    // Flip to top-left origin so coordinates read like a design file.
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)
    return ctx
}

func linearGradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: nil)!
}

let warm = linearGradient([rgb(1.00, 0.62, 0.26), rgb(1.00, 0.42, 0.30), rgb(0.93, 0.25, 0.48)])

func flamePath() -> CGPath {
    let p = CGMutablePath()
    let cx = s / 2
    // Outer flame: teardrop with a curled tip leaning right.
    p.move(to: CGPoint(x: cx + 10, y: 300))
    p.addCurve(to: CGPoint(x: cx + 150, y: 560), control1: CGPoint(x: cx + 40, y: 400), control2: CGPoint(x: cx + 160, y: 450))
    p.addCurve(to: CGPoint(x: cx, y: 735), control1: CGPoint(x: cx + 150, y: 660), control2: CGPoint(x: cx + 85, y: 735))
    p.addCurve(to: CGPoint(x: cx - 150, y: 575), control1: CGPoint(x: cx - 85, y: 735), control2: CGPoint(x: cx - 150, y: 670))
    p.addCurve(to: CGPoint(x: cx - 75, y: 430), control1: CGPoint(x: cx - 150, y: 515), control2: CGPoint(x: cx - 115, y: 470))
    p.addCurve(to: CGPoint(x: cx - 40, y: 515), control1: CGPoint(x: cx - 75, y: 470), control2: CGPoint(x: cx - 62, y: 500))
    p.addCurve(to: CGPoint(x: cx + 10, y: 300), control1: CGPoint(x: cx - 10, y: 430), control2: CGPoint(x: cx - 30, y: 360))
    p.closeSubpath()
    return p
}

func innerFlamePath() -> CGPath {
    let p = CGMutablePath()
    let cx = s / 2
    p.move(to: CGPoint(x: cx + 5, y: 520))
    p.addCurve(to: CGPoint(x: cx + 70, y: 640), control1: CGPoint(x: cx + 30, y: 570), control2: CGPoint(x: cx + 70, y: 590))
    p.addCurve(to: CGPoint(x: cx, y: 700), control1: CGPoint(x: cx + 70, y: 678), control2: CGPoint(x: cx + 38, y: 700))
    p.addCurve(to: CGPoint(x: cx - 70, y: 640), control1: CGPoint(x: cx - 38, y: 700), control2: CGPoint(x: cx - 70, y: 678))
    p.addCurve(to: CGPoint(x: cx + 5, y: 520), control1: CGPoint(x: cx - 70, y: 590), control2: CGPoint(x: cx - 20, y: 560))
    p.closeSubpath()
    return p
}

func drawRing(_ ctx: CGContext, color: CGColor, trackAlpha: CGFloat) {
    let center = CGPoint(x: s / 2, y: s / 2 + 8)
    let radius: CGFloat = 352
    ctx.setLineWidth(74)
    ctx.setLineCap(.round)
    // Track
    ctx.setStrokeColor(color.copy(alpha: trackAlpha)!)
    ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()
    // Progress (~78%), starting at 12 o'clock, clockwise on screen.
    let start = -CGFloat.pi / 2
    ctx.setStrokeColor(color)
    ctx.addArc(center: center, radius: radius, startAngle: start, endAngle: start + .pi * 2 * 0.78, clockwise: false)
    ctx.strokePath()
}

func render(dark: Bool) -> CGImage {
    let ctx = makeContext()
    let full = CGRect(x: 0, y: 0, width: s, height: s)

    if dark {
        ctx.setFillColor(rgb(0.07, 0.06, 0.08))
        ctx.fill(full)
    } else {
        ctx.drawLinearGradient(warm, start: .zero, end: CGPoint(x: s, y: s), options: [])
        // Soft highlight top-left for depth.
        let glow = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            colors: [rgb(1, 1, 1, 0.28), rgb(1, 1, 1, 0)] as CFArray, locations: [0, 1]
        )!
        ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 220, y: 160), startRadius: 0,
                               endCenter: CGPoint(x: 220, y: 160), endRadius: 700, options: [])
    }

    if dark {
        // Gradient-filled ring and flame on black.
        ctx.saveGState()
        ctx.setLineWidth(74)
        ctx.setLineCap(.round)
        ctx.addArc(center: CGPoint(x: s / 2, y: s / 2 + 8), radius: 352, startAngle: -.pi / 2,
                   endAngle: -.pi / 2 + .pi * 2 * 0.78, clockwise: false)
        ctx.replacePathWithStrokedPath()
        ctx.addPath(flamePath())
        ctx.clip()
        ctx.drawLinearGradient(warm, start: .zero, end: CGPoint(x: s, y: s), options: [])
        ctx.restoreGState()
        // Track
        ctx.setStrokeColor(rgb(1, 1, 1, 0.10))
        ctx.setLineWidth(74)
        ctx.addArc(center: CGPoint(x: s / 2, y: s / 2 + 8), radius: 352, startAngle: -.pi / 2 + .pi * 2 * 0.78 + 0.16,
                   endAngle: -.pi / 2 - 0.16, clockwise: false)
        ctx.strokePath()
        ctx.setFillColor(rgb(0.07, 0.06, 0.08))
        ctx.addPath(innerFlamePath())
        ctx.fillPath()
    } else {
        ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 30, color: rgb(0.45, 0.05, 0.15, 0.35))
        drawRing(ctx, color: rgb(1, 1, 1), trackAlpha: 0.25)
        ctx.setFillColor(rgb(1, 1, 1))
        ctx.addPath(flamePath())
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        // Inner flame cut in the gradient colour.
        ctx.saveGState()
        ctx.addPath(innerFlamePath())
        ctx.clip()
        ctx.drawLinearGradient(warm, start: CGPoint(x: 0, y: 480), end: CGPoint(x: 0, y: 720), options: [])
        ctx.restoreGState()
    }

    guard let image = ctx.makeImage() else { fatalError("image") }
    return image
}

func write(_ image: CGImage, to url: URL) {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        fatalError("dest")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("write") }
}

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
write(render(dark: false), to: outDir.appendingPathComponent("AppIcon.png"))
write(render(dark: true), to: outDir.appendingPathComponent("AppIcon-Dark.png"))
print("ok")
