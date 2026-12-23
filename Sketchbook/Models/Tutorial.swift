import SwiftUI
import UIKit

/// Which tutorial a sketch follows and how far the artist has got. Saved with
/// the document, so reopening the sketch resumes at the same step.
struct TutorialProgress: Codable, Equatable {
    var id: String
    var step: Int = 0
    /// The dashed guide on the canvas is shown.
    var showsGuide: Bool = true
}

enum TutorialTool { case brush, fill }

/// One shape of the finished picture, in a unit square (0…1, y down) that is
/// fitted into the middle of the canvas.
struct TutorialShape {
    var path: CGPath
    var fillHex: String?
    var strokeHex: String?
    /// Paint order in the finished picture (low = behind).
    var z: Double = 0
    /// Covers the whole canvas (a background colour), not the unit square.
    var fullCanvas = false
}

struct TutorialStep {
    var title: String
    var text: String
    /// Colours for this step, the first is selected when the step opens.
    var colors: [String]
    var tool: TutorialTool = .brush
    var shapes: [TutorialShape]
}

struct Tutorial: Identifiable {
    var id: String
    var title: String
    var subtitle: String
    var steps: [TutorialStep]

    static let all: [Tutorial] = [.bambooPanda, .panda]
    static func named(_ id: String) -> Tutorial? { all.first { $0.id == id } }

    /// The square the unit shapes are fitted into, in a canvas of `size`.
    static func frame(in size: CGSize) -> CGRect {
        let side = min(size.width, size.height) * 0.94
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
    }

    /// A shape's path in a canvas (or display area) of `size`.
    static func path(_ shape: TutorialShape, in size: CGSize) -> CGPath {
        if shape.fullCanvas { return CGPath(rect: CGRect(origin: .zero, size: size), transform: nil) }
        let f = frame(in: size)
        var t = CGAffineTransform(translationX: f.minX, y: f.minY).scaledBy(x: f.width, y: f.height)
        return shape.path.copy(using: &t) ?? shape.path
    }

    /// The picture as it looks once steps 0…`step` are done.
    func image(throughStep step: Int, size: CGSize, background: UIColor = .white) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let shapes = steps.prefix(step + 1).flatMap(\.shapes).sorted { $0.z < $1.z }
        let line = Tutorial.frame(in: size).width * 0.011
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            background.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            for shape in shapes {
                let path = Tutorial.path(shape, in: size)
                if let hex = shape.fillHex {
                    cg.addPath(path)
                    cg.setFillColor(UIColor(hex: hex).cgColor)
                    cg.fillPath()
                }
                if let hex = shape.strokeHex {
                    cg.addPath(path)
                    cg.setStrokeColor(UIColor(hex: hex).cgColor)
                    cg.setLineWidth(line)
                    cg.strokePath()
                }
            }
        }
    }
}

// MARK: - Shape helpers

private func oval(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, tilt degrees: CGFloat = 0) -> CGPath {
    var t = CGAffineTransform(translationX: cx, y: cy).rotated(by: degrees * .pi / 180)
    return CGPath(ellipseIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2), transform: &t)
}

private func shape(_ path: CGPath, fill: String? = nil, stroke: String? = nil, z: Double = 0) -> TutorialShape {
    TutorialShape(path: path, fillHex: fill, strokeHex: stroke, z: z)
}

// MARK: - Cute Panda

extension Tutorial {
    private static let black = "#1F1F24"
    private static let white = "#FFFFFF"
    private static let pink = "#FF9EB5"
    private static let green = "#5DBB63"
    private static let leaf = "#8BD17C"
    private static let darkGreen = "#3E8E41"
    private static let sky = "#CDEFE0"
    private static let grass = "#A8DFA0"

    static let panda: Tutorial = {
        // Mouth: a short line down from the nose, then a smile to each side.
        let mouth = CGMutablePath()
        mouth.move(to: CGPoint(x: 0.5, y: 0.492))
        mouth.addLine(to: CGPoint(x: 0.5, y: 0.512))
        mouth.addQuadCurve(to: CGPoint(x: 0.452, y: 0.514), control: CGPoint(x: 0.478, y: 0.545))
        mouth.move(to: CGPoint(x: 0.5, y: 0.512))
        mouth.addQuadCurve(to: CGPoint(x: 0.548, y: 0.514), control: CGPoint(x: 0.522, y: 0.545))

        // Bamboo: a slanted stalk with two joints and two leaves.
        let a = CGPoint(x: 0.615, y: 0.86), b = CGPoint(x: 0.80, y: 0.50)
        let len = hypot(b.x - a.x, b.y - a.y)
        let n = CGPoint(x: -(b.y - a.y) / len * 0.019, y: (b.x - a.x) / len * 0.019)
        let stalk = CGMutablePath()
        stalk.move(to: CGPoint(x: a.x + n.x, y: a.y + n.y))
        stalk.addLine(to: CGPoint(x: b.x + n.x, y: b.y + n.y))
        stalk.addLine(to: CGPoint(x: b.x - n.x, y: b.y - n.y))
        stalk.addLine(to: CGPoint(x: a.x - n.x, y: a.y - n.y))
        stalk.closeSubpath()
        let joints = CGMutablePath()
        for t in [CGFloat(0.36), 0.70] {
            let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            joints.move(to: CGPoint(x: p.x + n.x, y: p.y + n.y))
            joints.addLine(to: CGPoint(x: p.x - n.x, y: p.y - n.y))
        }
        func leafPath(from p: CGPoint, to q: CGPoint, bulge: CGFloat) -> CGPath {
            let m = CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2)
            let d = CGPoint(x: -(q.y - p.y) * bulge, y: (q.x - p.x) * bulge)
            let path = CGMutablePath()
            path.move(to: p)
            path.addQuadCurve(to: q, control: CGPoint(x: m.x + d.x, y: m.y + d.y))
            path.addQuadCurve(to: p, control: CGPoint(x: m.x - d.x, y: m.y - d.y))
            return path
        }
        let leafA = leafPath(from: CGPoint(x: 0.795, y: 0.52), to: CGPoint(x: 0.905, y: 0.43), bulge: 0.32)
        let leafB = leafPath(from: CGPoint(x: 0.775, y: 0.56), to: CGPoint(x: 0.90, y: 0.58), bulge: 0.30)

        return Tutorial(id: "panda", title: "Cute Panda", subtitle: "10 easy steps, with colours", steps: [
            TutorialStep(
                title: "Head",
                text: "Draw a big round head in the upper middle of the page. A slightly wide circle looks cutest. Follow the dashed guide.",
                colors: [black],
                shapes: [shape(oval(0.5, 0.38, 0.27, 0.235), fill: white, stroke: black)]),
            TutorialStep(
                title: "Ears",
                text: "Add a round ear on each side at the top of the head. Then choose Fill and tap inside each ear to colour it black.",
                colors: [black],
                shapes: [shape(oval(0.285, 0.185, 0.095, 0.09), fill: black, stroke: black, z: -1),
                         shape(oval(0.715, 0.185, 0.095, 0.09), fill: black, stroke: black, z: -1)]),
            TutorialStep(
                title: "Eye patches",
                text: "Draw two egg shapes that lean towards the nose. Fill them black: these are the panda's famous eye patches.",
                colors: [black],
                shapes: [shape(oval(0.385, 0.385, 0.066, 0.088, tilt: 22), fill: black, stroke: black, z: 1),
                         shape(oval(0.615, 0.385, 0.066, 0.088, tilt: -22), fill: black, stroke: black, z: 1)]),
            TutorialStep(
                title: "Shiny eyes",
                text: "Pick white and paint a round eye inside each patch. Switch to black for a small pupil, then add a tiny white sparkle.",
                colors: [white, black],
                shapes: [shape(oval(0.393, 0.378, 0.031, 0.031), fill: white, z: 2),
                         shape(oval(0.607, 0.378, 0.031, 0.031), fill: white, z: 2),
                         shape(oval(0.397, 0.382, 0.017, 0.017), fill: black, z: 3),
                         shape(oval(0.603, 0.382, 0.017, 0.017), fill: black, z: 3),
                         shape(oval(0.403, 0.374, 0.006, 0.006), fill: white, z: 4),
                         shape(oval(0.609, 0.374, 0.006, 0.006), fill: white, z: 4)]),
            TutorialStep(
                title: "Nose and smile",
                text: "Draw a small oval nose between the eyes and colour it in. Add a short line down and a little smile on each side.",
                colors: [black],
                shapes: [shape(oval(0.5, 0.473, 0.03, 0.02), fill: black, stroke: black, z: 2),
                         shape(mouth, stroke: black, z: 2)]),
            TutorialStep(
                title: "Rosy cheeks",
                text: "Pick pink and add a soft oval on each cheek, just under the eye patches. Fill them in.",
                colors: [pink],
                shapes: [shape(oval(0.315, 0.468, 0.044, 0.028), fill: pink, z: 2),
                         shape(oval(0.685, 0.468, 0.044, 0.028), fill: pink, z: 2)]),
            TutorialStep(
                title: "Body",
                text: "Back to black. Draw a round, chubby body under the head. Leave the tummy white.",
                colors: [black],
                shapes: [shape(oval(0.5, 0.735, 0.215, 0.185), fill: white, stroke: black, z: -3)]),
            TutorialStep(
                title: "Arms and feet",
                text: "Draw two arms hugging the tummy and two oval feet at the bottom. Fill them black, then add pink paw pads on the feet.",
                colors: [black, pink],
                shapes: [shape(oval(0.31, 0.68, 0.062, 0.105, tilt: 25), fill: black, stroke: black, z: 6),
                         shape(oval(0.69, 0.68, 0.062, 0.105, tilt: -25), fill: black, stroke: black, z: 6),
                         shape(oval(0.385, 0.90, 0.088, 0.058), fill: black, stroke: black, z: 5),
                         shape(oval(0.615, 0.90, 0.088, 0.058), fill: black, stroke: black, z: 5),
                         shape(oval(0.385, 0.905, 0.034, 0.026), fill: pink, z: 7),
                         shape(oval(0.615, 0.905, 0.034, 0.026), fill: pink, z: 7)]),
            TutorialStep(
                title: "Bamboo snack",
                text: "Pick green and draw a slanted bamboo stalk in the panda's paw. Fill it, add two dark joints and two light green leaves.",
                colors: [green, darkGreen, leaf],
                shapes: [shape(stalk, fill: green, stroke: darkGreen, z: 5.5),
                         shape(joints, stroke: darkGreen, z: 5.6),
                         shape(leafA, fill: leaf, stroke: darkGreen, z: 5.4),
                         shape(leafB, fill: leaf, stroke: darkGreen, z: 5.4)]),
            TutorialStep(
                title: "Background",
                text: "Choose Fill, pick a soft colour and tap the empty paper around your panda. Add a patch of grass, then sign your drawing!",
                colors: [sky, grass],
                tool: .fill,
                shapes: [TutorialShape(path: CGPath(rect: .zero, transform: nil), fillHex: sky, z: -10, fullCanvas: true),
                         shape(oval(0.5, 0.945, 0.44, 0.05), fill: grass, z: -9)]),
        ])
    }()
}

// MARK: - Seated panda, three-quarter view

extension Tutorial {
    static let bambooPanda: Tutorial = {
        // Quadratic outlines in a 1000-unit sketch square. The same paths
        // drive the faint tracing guides and the coloured reference.
        func outline(_ start: CGPoint, _ arcs: [(CGFloat, CGFloat, CGFloat, CGFloat)]) -> CGPath {
            let p = CGMutablePath()
            p.move(to: start)
            for (x, y, u, v) in arcs {
                p.addQuadCurve(to: CGPoint(x: u, y: v), control: CGPoint(x: x, y: y))
            }
            var scale = CGAffineTransform(scaleX: 0.001, y: 0.001)
            return p.copy(using: &scale)!
        }
        func heart(_ x: CGFloat, _ y: CGFloat) -> TutorialShape {
            let p = outline(CGPoint(x: x, y: y), [
                (x-42,y-9,x-33,y-29), (x-26,y-44,x-11,y-33),
                (x-6,y-54,x+8,y-43), (x+21,y-34,x,y)])
            return shape(p, fill: "#F47777")
        }
        let head = outline(CGPoint(x: 181, y: 409), [
            (138,290,256,171), (405,30,566,128), (671,194,681,324),
            (738,407,625,493), (518,577,324,532), (213,506,181,409)])
        let body = outline(CGPoint(x: 315, y: 526), [
            (182,774,296,842), (426,933,582,872), (688,822,574,519)])
        let stalk = outline(CGPoint(x: 455, y: 857), [
            (665,507,855,96), (870,91,888,108),
            (700,515,488,868), (472,875,455,857)])
        let leaves = outline(CGPoint(x: 802, y: 240), [
            (842,180,937,189), (888,235,802,240),
            (740,203,766,135), (807,177,802,240)])
        let smile = outline(CGPoint(x: 527, y: 397), [
            (530,411,532,425), (519,427,512,420), (536,436,551,411)])
        let arm = outline(CGPoint(x: 291, y: 609), [
            (325,541,396,608), (424,629,506,632), (581,642,514,705),
            (455,747,376,694), (291,630,291,609)])
        let pads = [0.435, 0.652].flatMap { x -> [TutorialShape] in
            [shape(oval(x, 0.869, 0.026, 0.022, tilt: -25), fill: pink, z: 9)] +
                [-0.027, 0.0, 0.027].map { dx in
                    shape(oval(x + dx, 0.822 + abs(dx)*0.4, 0.009, 0.011), fill: pink, z: 9)
                }
        }
        return Tutorial(id: "bamboo-panda", title: "Panda Hugging Bamboo",
                        subtitle: "9 steps • From sketch to colour", steps: [
            TutorialStep(title: "Tilt the head", text: "Start at the left cheek. Sweep up over the crown and down the right side. Round the cheeks and close the outline under the chin.",
                         colors: [black], shapes: [shape(head, fill: white, stroke: black)]),
            TutorialStep(title: "Round ears", text: "Add two little ears. Place the right ear higher to show the tilt. Fill only the parts above the head.",
                         colors: [black], shapes: [
                            shape(oval(0.25, 0.185, 0.063, 0.06), fill: black, z: -1),
                            shape(oval(0.58, 0.144, 0.054, 0.059), fill: black, z: -1)]),
            TutorialStep(title: "Eye patches", text: "Draw two black ovals that lean towards each other. Keep the far patch smaller and slightly higher.",
                         colors: [black], shapes: [
                            shape(oval(0.426, 0.398, 0.05, 0.078, tilt: 29), fill: black, z: 1),
                            shape(oval(0.609, 0.355, 0.039, 0.063, tilt: -38), fill: black, z: 1)]),
            TutorialStep(title: "A shy smile", text: "Darken the little nose and curve a smile beneath it. Switch to white and dot a glint near the inner edge of each patch.",
                         colors: [black, white], shapes: [
                            shape(oval(0.526, 0.397, 0.017, 0.011, tilt: -14), fill: black, z: 2),
                            shape(smile, stroke: black, z: 2),
                            shape(oval(0.447, 0.38, 0.012, 0.012), fill: white, z: 2),
                            shape(oval(0.593, 0.345, 0.01, 0.01), fill: white, z: 2)]),
            TutorialStep(title: "Seated body", text: "Start below the left cheek and draw a pear shape back up to the chin. Shade the collar black and leave the belly white.",
                         colors: [black], shapes: [
                            shape(body, fill: white, stroke: black, z: -4),
                            shape(oval(0.433, 0.536, 0.144, 0.057, tilt: -6), fill: black, z: -3)]),
            TutorialStep(title: "Bamboo and leaves", text: "Draw two long green lines from the belly up past the right cheek. Join the ends and colour the stalk. Add two pointed leaves and dark bands.",
                         colors: [green, leaf, darkGreen], shapes: [
                            shape(stalk, fill: green, stroke: darkGreen, z: 3),
                            shape(leaves, fill: leaf, stroke: darkGreen, z: 4),
                            shape(oval(0.803, 0.24, 0.024, 0.007, tilt: 26), fill: darkGreen, z: 5),
                            shape(oval(0.683, 0.482, 0.024, 0.007, tilt: 26), fill: darkGreen, z: 5)]),
            TutorialStep(title: "Hug the stalk", text: "Curve one arm across the tummy. Draw a smaller paw over the bamboo on the right. Paint both black so the stalk disappears behind the paws.",
                         colors: [black], shapes: [
                            shape(arm, fill: black, z: 6),
                            shape(oval(0.601, 0.629, 0.05, 0.067, tilt: -24), fill: black, z: 6)]),
            TutorialStep(title: "Little feet", text: "Rest a wide black foot across the base of the bamboo. Angle the smaller foot out to the right. Add one pink pad and three toes on each.",
                         colors: [black, pink], shapes: [
                            shape(oval(0.381, 0.852, 0.123, 0.067, tilt: 8), fill: black, z: 8),
                            shape(oval(0.633, 0.851, 0.064, 0.078, tilt: 30), fill: black, z: 8)] + pads),
            TutorialStep(title: "Blush and hearts", text: "Brush a touch of pink onto each cheek. Finish with two red hearts beside the left ear, then hide the guide to see your panda.",
                         colors: [pink, "#F47777"], shapes: [
                            shape(oval(0.325, 0.45, 0.033, 0.014, tilt: -12), fill: pink, z: 2),
                            shape(oval(0.654, 0.405, 0.02, 0.011, tilt: -12), fill: pink, z: 2),
                            heart(123, 211), heart(166, 132)])
        ])
    }()
}
