import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Run swift scripts/make_icon.swift output.png [ios|android|play|banner]
let args = CommandLine.arguments
let mode = args.count > 2 ? args[2] : "ios"
let width = mode == "play" ? 512 : mode == "android" ? 432 : 1024
let height = mode == "banner" ? 500 : width
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}
let ember = rgb(232/255,116/255,59/255)
let ink = rgb(0.11,0.106,0.098)
let paper = CGGradient(colorsSpace: space, colors: [rgb(0.985,0.978,0.958),rgb(0.925,0.912,0.878)] as CFArray, locations: [0,1])!
ctx.drawLinearGradient(paper, start: CGPoint(x: 0,y: height), end: CGPoint(x: width,y: 0), options: [])
ctx.saveGState()
ctx.translateBy(x: mode == "banner" ? 229 : CGFloat(width)/2, y: CGFloat(height)/2)
let scale: CGFloat = mode == "banner" ? 0.45 : CGFloat(width)/1024 * (mode == "android" ? 0.77 : 1)
ctx.scaleBy(x: scale, y: scale)
func disc(_ radius: CGFloat, _ color: CGColor) {
    ctx.setFillColor(color)
    ctx.fillEllipse(in: CGRect(x: -radius,y: -radius,width: radius*2,height: radius*2))
}
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0,height: -14), blur: 40*scale, color: rgb(0,0,0,0.2))
disc(375,ember)
ctx.restoreGState()
disc(320,rgb(1,1,1))
// A pencil and a hand-drawn, tapered flourish.
ctx.saveGState()
ctx.translateBy(x: -166, y: -135)
ctx.rotate(by: .pi/4)
ctx.setFillColor(ink)
ctx.move(to: .zero)
ctx.addLine(to: CGPoint(x: 105,y: 58))
ctx.addLine(to: CGPoint(x: 377,y: 58))
ctx.addLine(to: CGPoint(x: 377,y: -58))
ctx.addLine(to: CGPoint(x: 105,y: -58))
ctx.closePath()
ctx.fillPath()
ctx.setFillColor(rgb(1,1,1))
ctx.move(to: CGPoint(x: 58,y: 0))
ctx.addLine(to: CGPoint(x: 108,y: 26))
ctx.addLine(to: CGPoint(x: 108,y: -26))
ctx.fillPath()
ctx.fill(CGRect(x: 133,y: 9,width: 221,height: 13))
ctx.setFillColor(ember)
ctx.addPath(CGPath(roundedRect: CGRect(x: 396,y: -58,width: 78,height: 116), cornerWidth: 24,cornerHeight: 24,transform: nil))
ctx.fillPath()
ctx.fill(CGRect(x: 396,y: -58,width: 30,height: 116))
ctx.restoreGState()
ctx.setFillColor(ink)
ctx.move(to: CGPoint(x: -180,y: -175))
ctx.addCurve(to: CGPoint(x: 211,y: -109), control1: CGPoint(x: -35,y: -36), control2: CGPoint(x: 15,y: -223))
ctx.addCurve(to: CGPoint(x: -180,y: -175), control1: CGPoint(x: 92,y: -257), control2: CGPoint(x: -39,y: -111))
ctx.fillPath()
ctx.restoreGState()
if mode == "banner" {
    ctx.textPosition = CGPoint(x: 440,y: 226)
    let title = NSAttributedString(string: "LahLah Sketch", attributes: [
        NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 71, nil),
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink])
    CTLineDraw(CTLineCreateWithAttributedString(title),ctx)
}
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, UTType.png.identifier as CFString,1,nil)!
CGImageDestinationAddImage(dest,ctx.makeImage()!,nil)
precondition(CGImageDestinationFinalize(dest))
