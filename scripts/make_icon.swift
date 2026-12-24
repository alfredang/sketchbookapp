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
// The original Sketch design (squiggle and pencil), in the LahLah colours.
ctx.saveGState()
// Source coordinates are from the old 1024 icon, y pointing down.
ctx.scaleBy(x: 0.95, y: -0.95)
ctx.translateBy(x: -512, y: -558)
func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
func polygon(_ points: [CGPoint], _ color: CGColor) {
    ctx.setFillColor(color)
    ctx.addLines(between: points)
    ctx.closePath()
    ctx.fillPath()
}
ctx.setStrokeColor(ink)
ctx.setLineWidth(54)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.move(to: pt(266,614))
ctx.addCurve(to: pt(462,338), control1: pt(297,438), control2: pt(365,338))
ctx.addCurve(to: pt(648,548), control1: pt(556,338), control2: pt(648,438))
ctx.addCurve(to: pt(630,650), control1: pt(648,590), control2: pt(640,625))
ctx.addCurve(to: pt(758,389), control1: pt(690,600), control2: pt(735,515))
ctx.strokePath()
let outline = [pt(394,487), pt(489,512), pt(742,741), pt(742,751), pt(692,806), pt(682,806), pt(429,579)]
ctx.setStrokeColor(rgb(1,1,1))
ctx.setLineWidth(22)
ctx.addLines(between: outline)
ctx.closePath()
ctx.strokePath()
polygon(outline, ember)
polygon([pt(394,487), pt(489,512), pt(429,579)], rgb(252/255,230/255,180/255))
polygon([pt(394,487), pt(433,501), pt(412,524)], ink)
ctx.restoreGState()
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
