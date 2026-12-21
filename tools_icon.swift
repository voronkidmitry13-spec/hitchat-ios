import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Builds a full-bleed 1024x1024 app icon from the site logo: the logo's own lilac fills the whole square (no margins, no transparent corners).
let args = CommandLine.arguments
let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, nil)!
let logo = CGImageSourceCreateImageAtIndex(src, 0, nil)!
let cs = CGColorSpaceCreateDeviceRGB()

// sample the logo colour just inside the top edge
let sw = logo.width, sh = logo.height
let sctx = CGContext(data: nil, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sw * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
sctx.draw(logo, in: CGRect(x: 0, y: 0, width: sw, height: sh))
let px = sctx.data!.assumingMemoryBound(to: UInt8.self)
let sx = sw / 2, sy = sh - Int(Double(sh) * 0.07) // near the top edge (bitmap origin is bottom-left)
let o = (sy * sw + sx) * 4
let r = CGFloat(px[o]) / 255, g = CGFloat(px[o + 1]) / 255, b = CGFloat(px[o + 2]) / 255

let N = 1024
let ctx = CGContext(data: nil, width: N, height: N, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.setFillColor(red: r, green: g, blue: b, alpha: 1)
ctx.fill(CGRect(x: 0, y: 0, width: N, height: N))
ctx.interpolationQuality = .high
// slightly zoomed so the letter is as large as in the app logo and the rounded corners fall outside
let k: CGFloat = 1.0
let side = CGFloat(N) * k, off = (CGFloat(N) - side) / 2
ctx.draw(logo, in: CGRect(x: off, y: off, width: side, height: side))
let out = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[2]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, out, nil)
CGImageDestinationFinalize(dest)
print("icon ok", r, g, b)
