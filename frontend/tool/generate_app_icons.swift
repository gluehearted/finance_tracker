// Run from the repository root: swift frontend/tool/generate_app_icons.swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let canvas: CGFloat = 1024
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

func color(_ rgb: UInt32, alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat((rgb >> $0) & 255) / 255 }
    return CGColor(colorSpace: space, components: channels + [alpha])!
}

struct Outline {
    private let path = CGMutablePath()

    func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: CGPoint(x: x, y: y)) }
    func line(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: CGPoint(x: x, y: y)) }
    func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
    }
    func fill(_ context: CGContext, _ rgb: UInt32) {
        context.setFillColor(color(rgb))
        context.addPath(path)
        context.closePath()
        context.fillPath()
    }
}

func fill(_ context: CGContext, _ rgb: UInt32, _ draw: (Outline) -> Void) {
    let outline = Outline()
    draw(outline)
    outline.fill(context, rgb)
}

func ellipse(_ context: CGContext, _ rect: CGRect, _ rgb: UInt32) {
    context.setFillColor(color(rgb))
    context.fillEllipse(in: rect)
}

func gradient(_ context: CGContext, clippedTo path: CGPath, from: UInt32, to: UInt32) {
    let bounds = path.boundingBoxOfPath
    let colors = [color(from), color(to)] as CFArray
    let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
    context.saveGState()
    context.addPath(path)
    context.clip()
    context.drawLinearGradient(
        gradient,
        start: CGPoint(x: bounds.midX, y: bounds.minY),
        end: CGPoint(x: bounds.midX, y: bounds.maxY),
        options: []
    )
    context.restoreGState()
}

func kosi(in ctx: CGContext) {
    // Keep the ears and the wallet in the Android adaptive mask's safe zone.
    fill(ctx, 0xF5AD58) {
        $0.move(264, 447)
        $0.curve(267, 380, 270, 294, 292, 251)
        $0.curve(300, 232, 317, 227, 333, 240)
        $0.line(438, 325)
        $0.curve(485, 308, 543, 308, 589, 325)
        $0.line(690, 240)
        $0.curve(708, 226, 724, 233, 733, 251)
        $0.curve(754, 294, 758, 380, 760, 447)
        $0.curve(786, 515, 764, 593, 707, 633)
        $0.curve(640, 680, 384, 679, 317, 633)
        $0.curve(260, 594, 238, 515, 264, 447)
    }
    fill(ctx, 0xEE9078) {
        $0.move(305, 379)
        $0.curve(307, 335, 311, 297, 321, 279)
        $0.line(394, 339)
        $0.curve(359, 349, 330, 363, 305, 379)
    }
    fill(ctx, 0xEE9078) {
        $0.move(719, 379)
        $0.curve(717, 335, 713, 297, 703, 279)
        $0.line(630, 339)
        $0.curve(665, 349, 694, 363, 719, 379)
    }
    fill(ctx, 0xCE7030) {
        $0.move(494, 315)
        $0.curve(507, 314, 522, 314, 536, 315)
        $0.curve(536, 357, 528, 381, 515, 381)
        $0.curve(502, 381, 494, 357, 494, 315)
    }
    fill(ctx, 0xFFE7BC) {
        $0.move(335, 566)
        $0.curve(346, 521, 439, 495, 512, 500)
        $0.curve(589, 496, 674, 523, 689, 566)
        $0.curve(707, 630, 608, 650, 512, 649)
        $0.curve(416, 650, 316, 630, 335, 566)
    }
    ellipse(ctx, CGRect(x: 381, y: 438, width: 56, height: 65), 0x37251E)
    ellipse(ctx, CGRect(x: 392, y: 449, width: 17, height: 17), 0xFFF5DD)
    ctx.setStrokeColor(color(0x37251E))
    ctx.setLineWidth(16)
    ctx.setLineCap(.round)
    ctx.move(to: CGPoint(x: 580, y: 476))
    ctx.addQuadCurve(to: CGPoint(x: 640, y: 473), control: CGPoint(x: 608, y: 443))
    ctx.strokePath()
    fill(ctx, 0x69372A) {
        $0.move(490, 526)
        $0.curve(495, 521, 529, 521, 534, 526)
        $0.curve(535, 539, 522, 549, 512, 550)
        $0.curve(502, 549, 489, 539, 490, 526)
    }
    ellipse(ctx, CGRect(x: 354, y: 538, width: 45, height: 21), 0xEA936F)
    ellipse(ctx, CGRect(x: 625, y: 538, width: 45, height: 21), 0xEA936F)

    // A raised flap and a brass snap keep the wallet recognizable at small sizes.
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 663)
    ctx.rotate(by: -0.075)
    let base = CGRect(x: -172, y: -62, width: 344, height: 176)
    let outline = CGPath(roundedRect: base, cornerWidth: 41, cornerHeight: 41, transform: nil)
    ctx.setFillColor(color(0x143E36))
    ctx.addPath(outline)
    ctx.fillPath()
    let face = CGPath(roundedRect: base.insetBy(dx: 7, dy: 7), cornerWidth: 34, cornerHeight: 34, transform: nil)
    gradient(ctx, clippedTo: face, from: 0x43866D, to: 0x205648)
    fill(ctx, 0x164D41) {
        $0.move(172, -13)
        $0.line(103, -13)
        $0.curve(69, -13, 60, 37, 103, 40)
        $0.line(172, 40)
    }
    ellipse(ctx, CGRect(x: 105, y: 1, width: 27, height: 27), 0xF6CA69)
    ctx.restoreGState()
}

func export(_ size: Int, to path: String, adaptive: Bool = false) throws {
    let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: CGFloat(size) / canvas, y: -CGFloat(size) / canvas)
    if adaptive {
        ctx.translateBy(x: 51.2, y: 51.2)
        ctx.scaleBy(x: 0.9, y: 0.9)
    } else {
        let tile = CGPath(
            roundedRect: CGRect(x: 80, y: 72, width: 864, height: 864),
            cornerWidth: 196, cornerHeight: 196, transform: nil
        )
        gradient(ctx, clippedTo: tile, from: 0x254B42, to: 0x142F2B)
    }
    kosi(in: ctx)

    let url = root.appendingPathComponent(path)
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, ctx.makeImage()!, nil)
    if !CGImageDestinationFinalize(destination) {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
    }
}

for size in [16, 32, 64, 128, 256, 512, 1024] {
    try export(size, to: "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_\(size).png")
}
for (density, size) in [("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)] {
    let folder = "android/app/src/main/res/mipmap-\(density)"
    try export(size, to: "\(folder)/ic_launcher.png")
    try export(size * 9 / 4, to: "\(folder)/ic_launcher_foreground.png", adaptive: true)
}
