//
//  make-icon.swift
//  Binge
//
//  Draws Binge's app icon, a stack of episodes with the front one playing,
//  and writes every size into Binge/Assets.xcassets/AppIcon.appiconset.
//  The PNGs are committed, so this only needs running when the icon changes:
//
//    swiftc -o /tmp/make-icon scripts/make-icon.swift && /tmp/make-icon Binge/Assets.xcassets/AppIcon.appiconset
//
//  Drawn like Jon's other apps' icons: an 824 px rounded square on a 1024
//  canvas with a soft drop shadow. At 32 px and under it's simplified (two
//  screens, no progress bar) so it still reads in Finder lists. The iPad
//  gets one 1024 px picture that fills the whole square with no
//  transparency, because iPadOS rounds the corners itself.
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

/// Binge red, the app's accent colour.
let bingeRed = (r: 0.898, g: 0.180, b: 0.235)

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func verticalGradient(_ ctx: CGContext, top: CGColor, bottom: CGColor, from: CGFloat, to: CGFloat) {
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                              colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// A play triangle of height `h` centred on `c`, with rounded corners.
func playTriangle(_ ctx: CGContext, centre c: CGPoint, height h: CGFloat) {
    let w = h * 0.866
    let path = CGMutablePath()
    path.move(to: CGPoint(x: c.x - w / 3, y: c.y - h / 2))
    path.addLine(to: CGPoint(x: c.x - w / 3, y: c.y + h / 2))
    path.addLine(to: CGPoint(x: c.x + 2 * w / 3, y: c.y))
    path.closeSubpath()
    ctx.saveGState()
    ctx.setFillColor(rgb(1, 1, 1))
    ctx.setStrokeColor(rgb(1, 1, 1))
    ctx.setLineJoin(.round)
    ctx.setLineWidth(h * 0.12)
    ctx.addPath(path)
    ctx.drawPath(using: .fillStroke)
    ctx.restoreGState()
}

/// The icon in 1024-point coordinates; `simple` is the small-size version.
/// `square`: a plain square tile with no shadow, for the iPad.
func drawIcon(_ ctx: CGContext, simple: Bool, square: Bool = false) {
    // The tile: dark, with a drop shadow.
    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tile = square ? CGPath(rect: tileRect, transform: nil) : rounded(tileRect, 185)
    if !square {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.35))
        ctx.addPath(tile)
        ctx.setFillColor(rgb(0.05, 0.05, 0.06))
        ctx.fillPath()
        ctx.restoreGState()
    }

    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    verticalGradient(ctx, top: rgb(0.17, 0.17, 0.19), bottom: rgb(0.05, 0.05, 0.06), from: 924, to: 100)

    // The episodes: back ones fainter, offset up and to the right.
    let screen = simple ? CGSize(width: 560, height: 315) : CGSize(width: 500, height: 281)
    let origin = simple ? CGPoint(x: 190, y: 290) : CGPoint(x: 230, y: 330)
    let step: CGFloat = simple ? 90 : 62
    let layers: [(index: Int, alpha: Double)] = simple ? [(1, 0.45), (0, 1)] : [(2, 0.30), (1, 0.55), (0, 1)]
    for (index, alpha) in layers {
        let offset = CGFloat(index) * step
        let rect = CGRect(x: origin.x + offset, y: origin.y + offset, width: screen.width, height: screen.height)
        let shape = rounded(rect, simple ? 48 : 40)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0, 0, 0.5))
        ctx.addPath(shape)
        ctx.setFillColor(rgb(bingeRed.r, bingeRed.g, bingeRed.b, alpha))
        ctx.fillPath()
        ctx.restoreGState()
        if index == 0 {
            // The front episode gets a lighter-to-darker red and the play button.
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            verticalGradient(ctx, top: rgb(0.97, 0.33, 0.36), bottom: rgb(0.74, 0.11, 0.16), from: rect.maxY, to: rect.minY)
            ctx.restoreGState()
            playTriangle(ctx, centre: CGPoint(x: rect.midX + 8, y: rect.midY), height: simple ? 170 : 140)
        }
    }

    // How far through the front episode you are, like the app's progress bars.
    if !simple {
        ctx.addPath(rounded(CGRect(x: 230, y: 262, width: 500, height: 22), 11))
        ctx.setFillColor(rgb(1, 1, 1, 0.18))
        ctx.fillPath()
        ctx.addPath(rounded(CGRect(x: 230, y: 262, width: 330, height: 22), 11))
        ctx.setFillColor(rgb(bingeRed.r, bingeRed.g, bingeRed.b))
        ctx.fillPath()
    }
    ctx.restoreGState()
}

func png(pixels: Int, fullBleed: Bool = false) -> Data {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: (fullBleed ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    if fullBleed {
        // The tile scaled up to fill the square.
        ctx.scaleBy(x: 1024 / 824, y: 1024 / 824)
        ctx.translateBy(x: -100, y: -100)
    }
    drawIcon(ctx, simple: pixels <= 32, square: fullBleed)
    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, ctx.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("Couldn't encode a \(pixels) px PNG") }
    return data as Data
}

// MARK: - Write the icon set

guard CommandLine.arguments.count == 2 else {
    print("Usage: make-icon <path to AppIcon.appiconset>")
    exit(1)
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

/// macOS icon slots: point size and scale.
let slots: [(size: Int, scale: Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2),
                                        (256, 1), (256, 2), (512, 1), (512, 2)]
var images: [[String: String]] = []
for slot in slots {
    let name = "icon_\(slot.size)x\(slot.size)\(slot.scale == 2 ? "@2x" : "").png"
    try png(pixels: slot.size * slot.scale).write(to: folder.appendingPathComponent(name))
    images.append(["filename": name, "idiom": "mac", "scale": "\(slot.scale)x", "size": "\(slot.size)x\(slot.size)"])
}
// iPad: one picture; Xcode makes the smaller sizes from it.
try png(pixels: 1024, fullBleed: true).write(to: folder.appendingPathComponent("icon_ios_1024.png"))
images.append(["filename": "icon_ios_1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"])
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: folder.appendingPathComponent("Contents.json"))
print("Wrote \(slots.count) Mac icon sizes and the iPad icon to \(folder.path)")
