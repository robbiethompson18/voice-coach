// Draws the app icon. Run: swiftc -O make-icon.swift -o /tmp/make-icon && /tmp/make-icon VoiceCoach/Assets.xcassets/AppIcon.appiconset/icon.png
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import Foundation
let size = 1024.0
let out = CommandLine.arguments[1]
let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func c(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
// background gradient
let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c(0.10,0.12,0.16), c(0.04,0.05,0.07)] as CFArray, locations: [0,1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: size), end: CGPoint(x: 0, y: 0), options: [])
let mid = size * 0.5
// yellow and green bands
ctx.setFillColor(c(0.98,0.80,0.08,0.16)); ctx.fill(CGRect(x: 0, y: mid - 150, width: size, height: 300))
ctx.setFillColor(c(0.29,0.87,0.50,0.30)); ctx.fill(CGRect(x: 0, y: mid - 62, width: size, height: 124))
ctx.setFillColor(c(0.29,0.87,0.50,0.75)); ctx.fill(CGRect(x: 0, y: mid - 3, width: size, height: 6))
// trace: starts high, swoops below, settles on the line
func y(_ x: Double) -> Double {
  let t = x / size
  return mid + 340 * exp(-2.4 * (t - 0.09)) * cos(2 * .pi * 1.15 * (t - 0.09))
}
func color(_ dev: Double) -> CGColor { abs(dev) < 62 ? c(0.29,0.87,0.50) : abs(dev) < 150 ? c(0.98,0.80,0.08) : c(0.97,0.44,0.44) }
ctx.setLineWidth(46); ctx.setLineCap(.round)
var x = 90.0
while x < 860 {
  let nx = x + 6
  ctx.setStrokeColor(color(y(x) - mid))
  ctx.move(to: CGPoint(x: x, y: y(x))); ctx.addLine(to: CGPoint(x: nx, y: y(nx))); ctx.strokePath()
  x = nx
}
// head dot
ctx.setFillColor(c(0.29,0.87,0.50)); ctx.fillEllipse(in: CGRect(x: 860 - 52, y: y(860) - 52, width: 104, height: 104))
ctx.setStrokeColor(c(1,1,1,0.9)); ctx.setLineWidth(10); ctx.strokeEllipse(in: CGRect(x: 860 - 52, y: y(860) - 52, width: 104, height: 104))
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
CGImageDestinationFinalize(dest)
