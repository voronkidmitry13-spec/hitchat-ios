import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Builds the app icons from the site logo: the logo's own colour fills the whole square (no margins, no transparent
// corners, no alpha), written as plain PNG files the system and sideloading tools can always read.
// usage: mkicon logo.png outDir
let args = CommandLine.arguments
let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil)!
let logo = CGImageSourceCreateImageAtIndex(src, 0, nil)!
let cs = CGColorSpaceCreateDeviceRGB()

// colour just inside the top edge of the logo
let sw = logo.width, sh = logo.height
let sctx = CGContext(data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sw * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
sctx.draw(logo, in: CGRect(x: 0, y: 0, width: sw, height: sh))
let px = sctx.data!.assumingMemoryBound(to: UInt8.self)
let sy = sh - Int(Double(sh) * 0.07), sx = sw / 2
let o = (sy * sw + sx) * 4
let r = CGFloat(px[o]) / 255, g = CGFloat(px[o + 1]) / 255, b = CGFloat(px[o + 2]) / 255

func render(_ n: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(red: r, green: g, blue: b, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: n, height: n))
    ctx.interpolationQuality = .high
    ctx.draw(logo, in: CGRect(x: 0, y: 0, width: n, height: n))
    return ctx.makeImage()!
}
func write(_ img: CGImage, _ path: String) {
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, img, [kCGImagePropertyHasAlpha: false] as CFDictionary)
    CGImageDestinationFinalize(d)
}
let dir = args[2]
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for (name, size) in [("AppIcon60x60@2x.png", 120), ("AppIcon60x60@3x.png", 180), ("AppIcon76x76@2x~ipad.png", 152), ("AppIcon83.5x83.5@2x~ipad.png", 167), ("AppIcon76x76~ipad.png", 76), ("AppIcon60x60.png", 60), ("iTunesArtwork.png", 1024)] {
    write(render(size), dir + "/" + name)
}
print("icons ok", r, g, b)
