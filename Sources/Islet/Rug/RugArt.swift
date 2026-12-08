import AppKit
import CoreGraphics

/// The rug's weave: drawn once per pattern and size into a bitmap, so moving and rippling it is cheap.
enum RugPattern: String, CaseIterable, Identifiable {
    case persian, navy, emerald, kilim, modern

    var id: String { rawValue }

    var title: String {
        switch self {
        case .persian: "Acem (kırmızı)"
        case .navy: "Lacivert"
        case .emerald: "Zümrüt"
        case .kilim: "Kilim"
        case .modern: "Modern"
        }
    }

    fileprivate var palette: RugPalette {
        switch self {
        case .persian:
            RugPalette(field: 0x8E1B1B, fieldMotif: 0xC2462E, border: 0x1E2A55, borderMotif: 0xD9A441,
                       medallion: 0x1E2A55, medallionInner: 0xE9D9B4, accent: 0xD9A441, cream: 0xEFE2C4, dark: 0x2A1210)
        case .navy:
            RugPalette(field: 0x1C2856, fieldMotif: 0x34467F, border: 0x8C2020, borderMotif: 0xE0B45A,
                       medallion: 0x9C2A22, medallionInner: 0xEEDCB5, accent: 0xE0B45A, cream: 0xF0E4C8, dark: 0x0F142C)
        case .emerald:
            RugPalette(field: 0x1F5A48, fieldMotif: 0x2F7A62, border: 0x6E1F2A, borderMotif: 0xE3C27A,
                       medallion: 0x6E1F2A, medallionInner: 0xF1E3C2, accent: 0xE3C27A, cream: 0xF1E6CC, dark: 0x0E2A22)
        case .kilim:
            RugPalette(field: 0xB0412B, fieldMotif: 0xE59A3A, border: 0x23383F, borderMotif: 0xEFD9A8,
                       medallion: 0x2D6A6F, medallionInner: 0xEFD9A8, accent: 0xE59A3A, cream: 0xF2E3C3, dark: 0x3B1A12)
        case .modern:
            RugPalette(field: 0xD9CBB3, fieldMotif: 0xC7B496, border: 0xBFAE90, borderMotif: 0x8E7A5C,
                       medallion: 0x6F7F74, medallionInner: 0xE9DFCC, accent: 0xB86B4B, cream: 0xF1EADC, dark: 0x6A5B45)
        }
    }
}

private struct RugPalette {
    let field, fieldMotif, border, borderMotif, medallion, medallionInner, accent, cream, dark: UInt32
}

private extension CGColor {
    static func hex(_ v: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: a)
    }
}

enum RugArt {
    /// How far the fringe reaches past each short end, as a share of the rug's height.
    static func fringe(for size: CGSize) -> CGFloat { min(size.width, size.height) * 0.07 }

    /// Draws a rug of `size` points (fringe included) at `scale` pixels per point. Top-left origin.
    ///
    /// The design is drawn once at the size of the knots (one pixel per knot, so it averages the way wool
    /// does), then every knot is "tied" into the final picture: a little rounded tuft with its own shade,
    /// dye bands (abrash) running across the rug, a sheen along the pile, wrapped edges and knotted fringe.
    static func image(_ pattern: RugPattern, size: CGSize, scale: CGFloat = 2) -> CGImage? {
        let pw = max(1, Int(size.width * scale)), ph = max(1, Int(size.height * scale))
        var rng = RugRandom(seed: pattern.rawValue.unicodeScalars.reduce(UInt64(7)) { $0 &* 31 &+ UInt64($1.value) })
        let p = pattern.palette
        let fringe = fringe(for: size)
        let body = CGRect(x: fringe, y: 0, width: size.width - fringe * 2, height: size.height)
        let short = min(body.width, body.height)

        // 1. The design, one pixel per knot.
        let knotTarget = max(1.25, short / 120)
        let kw = max(8, Int((body.width / knotTarget).rounded())), kh = max(8, Int((body.height / knotTarget).rounded()))
        var design = [UInt8](repeating: 0, count: kw * kh * 4)
        let drewDesign = design.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: kw, height: kh, bitsPerComponent: 8, bytesPerRow: kw * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.translateBy(x: 0, y: CGFloat(kh))
            ctx.scaleBy(x: CGFloat(kw) / body.width, y: -CGFloat(kh) / body.height)
            ctx.translateBy(x: -body.minX, y: -body.minY)
            let unit = body.width / CGFloat(kw)
            switch pattern {
            case .kilim: drawKilim(ctx, body, p, &rng)
            case .modern: drawModern(ctx, body, p, &rng)
            default: drawPersian(ctx, body, p, unit, &rng)
            }
            return true
        }
        guard drewDesign else { return nil }

        // 2. The fringe, drawn into the final picture first; the knotted body goes over its roots.
        var pixels = [UInt8](repeating: 0, count: pw * ph * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let drewFringe = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: pw * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.translateBy(x: 0, y: CGFloat(ph))
            ctx.scaleBy(x: scale, y: -scale)
            drawFringe(ctx, body: body, knot: body.height / CGFloat(kh), p: p, rng: &rng)
            return true
        }
        guard drewFringe else { return nil }

        // 3. Every knot.
        tie(into: &pixels, width: pw, height: ph, scale: scale, body: body, design: design, kw: kw, kh: kh,
            pattern: pattern, p: p, rng: &rng)

        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: pw, height: ph, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: pw * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    // MARK: Knots, edges and light

    private static func tie(into pixels: inout [UInt8], width pw: Int, height ph: Int, scale: CGFloat, body: CGRect,
                            design: [UInt8], kw: Int, kh: Int, pattern: RugPattern, p: RugPalette, rng: inout RugRandom) {
        let knotW = Double(body.width) / Double(kw), knotH = Double(body.height) / Double(kh)
        let bodyW = Double(body.width), bodyH = Double(body.height)
        let short = min(bodyW, bodyH)
        // Wrapped cord along the long edges, and a narrow flat-woven band where the fringe starts.
        let cord = max(knotH * 1.3, 2.0)
        let endBand = max(knotW * 2.2, short * 0.016)

        // Dye bands: runs of knots tied from one batch of wool, a shade lighter or darker than the next.
        let abrashScale: Double = pattern == .modern ? 0.35 : 1
        var bandShade = [Double](repeating: 1, count: kw), bandWarm = [Double](repeating: 0, count: kw)
        var k = 0
        while k < kw {
            let length = Int(rng.next(5, 26))
            let shade = rng.next(0, 1) < 0.55 ? 1 + rng.next(-0.065, 0.03) * abrashScale : 1
            let warm = rng.next(-0.022, 0.022) * abrashScale
            for i in k..<min(kw, k + length) { bandShade[i] = shade; bandWarm[i] = warm }
            k += length
        }

        let px0 = max(0, Int((body.minX * scale).rounded())), px1 = min(pw, Int((body.maxX * scale).rounded()))
        // Per column and per row values, worked out once.
        var colKnot = [Int](repeating: 0, count: pw), colU = [Double](repeating: 0, count: pw), colX = [Double](repeating: 0, count: pw)
        for px in px0..<px1 {
            let x = (Double(px) + 0.5) / Double(scale) - Double(body.minX)
            let fk = x / knotW
            colKnot[px] = min(kw - 1, max(0, Int(fk)))
            colU[px] = fk - Double(colKnot[px])
            colX[px] = x
        }
        var rowKnot = [Int](repeating: 0, count: ph), rowV = [Double](repeating: 0, count: ph), rowY = [Double](repeating: 0, count: ph)
        for py in 0..<ph {
            let y = (Double(py) + 0.5) / Double(scale)
            let fk = y / knotH
            rowKnot[py] = min(kh - 1, max(0, Int(fk)))
            rowV[py] = fk - Double(rowKnot[py])
            rowY[py] = y
        }
        func rgb(_ v: UInt32) -> (Double, Double, Double) {
            (Double((v >> 16) & 0xFF), Double((v >> 8) & 0xFF), Double(v & 0xFF))
        }
        let cordColor = mix(rgb(p.dark), rgb(p.border), 0.78)
        let endColor = mix(rgb(p.cream), rgb(p.dark), 0.12)

        pixels.withUnsafeMutableBufferPointer { out in
            design.withUnsafeBufferPointer { src in
                for py in 0..<ph {
                    let ky = rowKnot[py], v = rowV[py], y = rowY[py]
                    // Abrash boundaries wander a little from row to row, as they do in a hand-knotted rug.
                    let wander = Int((1.6 * sin(Double(ky) * 0.17 + 1.3) + 1.1 * sin(Double(ky) * 0.53)).rounded())
                    let distanceToLongEdge = min(y, bodyH - y)
                    for px in px0..<px1 {
                        let kx = colKnot[px], u = colU[px], x = colX[px]
                        var r: Double, g: Double, b: Double
                        var shade: Double
                        let fibre = (hash(px, py) - 0.5) * 0.07
                        if distanceToLongEdge < cord {
                            // The wrapped edge cord: round across, wound diagonally.
                            (r, g, b) = cordColor
                            let t = distanceToLongEdge / cord
                            let across = 1.12 - 0.55 * pow((t - 0.55) * 1.9, 2)
                            let w = (x * 0.9 + y).truncatingRemainder(dividingBy: 1.5) / 1.5
                            shade = across * (0.88 + 0.24 * (1 - abs(w - 0.5) * 2)) + fibre
                        } else if min(x, bodyW - x) < endBand {
                            // Flat weave before the fringe: fine ribs across.
                            (r, g, b) = endColor
                            let rib = (y / (knotH * 0.75)).truncatingRemainder(dividingBy: 1)
                            shade = 0.9 + 0.14 * (1 - abs(rib - 0.5) * 2) + fibre
                        } else {
                            let i = (ky * kw + kx) * 4
                            r = Double(src[i]); g = Double(src[i + 1]); b = Double(src[i + 2])
                            // The tuft: rounded, lit from the side the pile leans away from.
                            let dx = (u - 0.42) * 2, dy = (v - 0.5) * 2
                            switch pattern {
                            case .kilim:
                                shade = 1.05 - 0.16 * dy * dy - 0.03 * dx * dx
                            case .modern:
                                shade = 1.03 - 0.06 * dx * dx - 0.08 * dy * dy
                            default:
                                shade = 1.06 - 0.09 * dx * dx - 0.14 * dy * dy
                            }
                            shade *= 1 + (hash(kx &* 7 &+ 3, ky &* 13 &+ 5) - 0.5) * 0.07
                            let band = min(kw - 1, max(0, kx + wander))
                            shade *= bandShade[band]
                            r *= 1 + bandWarm[band]; b *= 1 - bandWarm[band]
                            shade += fibre
                        }
                        // Sheen along the pile, a soft light from above, and a little wear toward the edges.
                        let nx = x / bodyW, ny = y / bodyH
                        let light = (1 + 0.05 * (0.5 - nx) * 2) * (1 + 0.03 * (0.5 - ny) * 2)
                        let ex = (nx - 0.5) * 2, ey = (ny - 0.5) * 2
                        let vignette = 1 - 0.11 * pow(min(1, ex * ex * 0.6 + ey * ey * 0.6), 1.6)
                        let f = shade * light * vignette
                        let o = (py * pw + px) * 4
                        out[o] = UInt8(max(0, min(255, r * f)))
                        out[o + 1] = UInt8(max(0, min(255, g * f)))
                        out[o + 2] = UInt8(max(0, min(255, b * f)))
                        out[o + 3] = 255
                    }
                }
            }
        }
    }

    private static func mix(_ a: (Double, Double, Double), _ b: (Double, Double, Double), _ t: Double) -> (Double, Double, Double) {
        (a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t, a.2 + (b.2 - a.2) * t)
    }

    /// A steady pseudo-random 0…1 for a pixel or a knot.
    private static func hash(_ x: Int, _ y: Int) -> Double {
        var h = UInt64(truncatingIfNeeded: x) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(truncatingIfNeeded: y) &* 0xC2B2_AE3D_27D4_EB4F
        h ^= h >> 29
        h = h &* 0xBF58_476D_1CE4_E5B9
        h ^= h >> 32
        return Double(h & 0xFFFF) / 65535
    }

    /// Warp threads gathered into knotted tassels at both short ends.
    private static func drawFringe(_ ctx: CGContext, body: CGRect, knot: CGFloat, p: RugPalette, rng: inout RugRandom) {
        ctx.setLineCap(.round)
        let length = body.minX
        let gap = max(1.3, knot * 1.05)
        let perBundle = 5
        let cord = max(knot * 1.3, 2.0)
        var threads: [CGFloat] = []
        var y = body.minY + cord + gap / 2
        while y < body.maxY - cord - gap / 4 {
            threads.append(y)
            y += gap
        }
        let cream = CGColor.hex(p.cream)
        let creamShadow = CGColor.hex(0x3A2A1A, 0.22)
        for side in [-1.0, 1.0] {
            let edge = side < 0 ? body.minX : body.maxX
            var start = 0
            while start < threads.count {
                let bundle = Array(threads[start..<min(threads.count, start + perBundle)])
                start += perBundle
                let center = bundle.reduce(0, +) / CGFloat(bundle.count)
                let knotAt = length * CGFloat(rng.next(0.26, 0.34))
                let lean = CGFloat(rng.next(-0.9, 0.9))
                var paths: [(CGMutablePath, CGFloat)] = []
                for ty in bundle {
                    let end = length * CGFloat(rng.next(0.8, 0.98))
                    let splay = (ty - center) * CGFloat(rng.next(0.5, 0.95)) + lean + CGFloat(rng.next(-0.5, 0.5))
                    let path = CGMutablePath()
                    path.move(to: CGPoint(x: edge, y: ty))
                    path.addQuadCurve(to: CGPoint(x: edge + CGFloat(side) * knotAt, y: center + (ty - center) * 0.22),
                                      control: CGPoint(x: edge + CGFloat(side) * knotAt * 0.55, y: ty))
                    path.addQuadCurve(to: CGPoint(x: edge + CGFloat(side) * end, y: center + splay),
                                      control: CGPoint(x: edge + CGFloat(side) * (knotAt + end) / 2, y: center + splay * 0.4))
                    paths.append((path, CGFloat(rng.next(0.8, 1))))
                }
                // Shadow on the floor, then the threads, then a glint along each.
                for (path, _) in paths {
                    ctx.saveGState()
                    ctx.translateBy(x: 0, y: 0.7)
                    ctx.addPath(path)
                    ctx.setStrokeColor(creamShadow)
                    ctx.setLineWidth(gap * 0.95)
                    ctx.strokePath()
                    ctx.restoreGState()
                }
                for (path, alpha) in paths {
                    ctx.addPath(path)
                    ctx.setStrokeColor(cream.copy(alpha: alpha) ?? cream)
                    ctx.setLineWidth(gap * 0.62)
                    ctx.strokePath()
                }
                for (path, _) in paths {
                    ctx.saveGState()
                    ctx.translateBy(x: 0, y: -gap * 0.12)
                    ctx.addPath(path)
                    ctx.setStrokeColor(CGColor.hex(0xFFFFFF, 0.22))
                    ctx.setLineWidth(gap * 0.18)
                    ctx.strokePath()
                    ctx.restoreGState()
                }
                // The knot that gathers the tassel.
                let kx = edge + CGFloat(side) * length * 0.3
                let span = max(gap * 1.6, (bundle.last! - bundle.first!) * 0.42)
                let knotRect = CGRect(x: kx - gap * 0.9, y: center - span / 2, width: gap * 1.8, height: span)
                ctx.setFillColor(creamShadow)
                ctx.fillEllipse(in: knotRect.offsetBy(dx: 0, dy: 0.6))
                ctx.setFillColor(CGColor.hex(p.cream))
                ctx.fillEllipse(in: knotRect)
                ctx.setFillColor(CGColor.hex(0x000000, 0.12))
                ctx.fillEllipse(in: knotRect.insetBy(dx: gap * 0.2, dy: span * 0.15).offsetBy(dx: 0, dy: span * 0.12))
            }
        }
    }

    // MARK: Persian (medallion, corners, vine border, herati field)

    private static func drawPersian(_ ctx: CGContext, _ body: CGRect, _ p: RugPalette, _ unit: CGFloat, _ rng: inout RugRandom) {
        let short = min(body.width, body.height)
        let line = max(unit * 0.9, short * 0.006)
        ctx.setFillColor(.hex(p.dark))
        ctx.fill(body)

        // Borders: guard stripe, main band, guard stripe.
        let guardWidth = short * 0.03
        let band = short * 0.125
        var r = body.insetBy(dx: short * 0.02, dy: short * 0.02)
        ctx.setFillColor(.hex(p.cream))
        ctx.fill(r)
        r = r.insetBy(dx: guardWidth * 0.3, dy: guardWidth * 0.3)
        ctx.setFillColor(.hex(p.medallion))
        ctx.fill(r)
        guardDots(ctx, r.insetBy(dx: guardWidth * 0.35, dy: guardWidth * 0.35), spacing: guardWidth * 0.9, size: guardWidth * 0.32, color: .hex(p.accent))
        r = r.insetBy(dx: guardWidth * 0.7, dy: guardWidth * 0.7)
        ctx.setFillColor(.hex(p.cream))
        ctx.fill(r)
        r = r.insetBy(dx: line, dy: line)
        ctx.setFillColor(.hex(p.border))
        ctx.fill(r)
        vineBorder(ctx, outer: r, band: band, line: line, p: p)
        r = r.insetBy(dx: band, dy: band)
        ctx.setFillColor(.hex(p.cream))
        ctx.fill(r)
        r = r.insetBy(dx: line, dy: line)
        ctx.setFillColor(.hex(p.accent))
        ctx.fill(r)
        r = r.insetBy(dx: guardWidth * 0.35, dy: guardWidth * 0.35)
        let field = r
        ctx.setFillColor(.hex(p.field))
        ctx.fill(field)

        ctx.saveGState()
        ctx.clip(to: field)
        // Field: a herati lattice — vines in diamonds, a rosette at every crossing, leaves along the vines.
        let cell = short * 0.12
        let rowStep = cell * 0.62
        var row = 0
        var y = field.minY
        ctx.setStrokeColor(.hex(p.fieldMotif, 0.75))
        ctx.setLineWidth(line)
        var nodes: [CGPoint] = []
        while y < field.maxY + rowStep {
            var x = field.minX + (row.isMultiple(of: 2) ? 0 : cell / 2)
            while x < field.maxX + cell {
                nodes.append(CGPoint(x: x, y: y))
                // Two vines down to the next row.
                ctx.move(to: CGPoint(x: x, y: y))
                ctx.addLine(to: CGPoint(x: x + cell / 2, y: y + rowStep))
                ctx.move(to: CGPoint(x: x, y: y))
                ctx.addLine(to: CGPoint(x: x - cell / 2, y: y + rowStep))
                x += cell
            }
            y += rowStep
            row += 1
        }
        ctx.strokePath()
        let angle = atan2(rowStep, cell / 2)
        for node in nodes {
            for dir in [-1.0, 1.0] {
                let mid = CGPoint(x: node.x + CGFloat(dir) * cell / 4, y: node.y + rowStep / 2)
                leaf(ctx, mid, length: cell * 0.3, width: cell * 0.11, angle: CGFloat(dir) * angle, color: .hex(p.accent, 0.85))
            }
            flower(ctx, node, radius: cell * 0.2, petals: 4, color: .hex(p.fieldMotif), center: .hex(p.cream, 0.9))
        }
        // Quarter medallions in the corners, the same family as the middle one.
        let qrx = field.width * 0.22, qry = field.height * 0.34
        for corner in [CGPoint(x: field.minX, y: field.minY), CGPoint(x: field.maxX, y: field.minY),
                       CGPoint(x: field.minX, y: field.maxY), CGPoint(x: field.maxX, y: field.maxY)] {
            medallion(ctx, center: corner, rx: qrx, ry: qry, short: short, line: line, p: p, simple: true)
        }
        ctx.restoreGState()

        // The middle medallion with pendants along the long axis.
        let c = CGPoint(x: field.midX, y: field.midY)
        let rx = field.width * 0.26, ry = field.height * 0.4
        for n in [-1.0, 1.0] {
            let pc = CGPoint(x: c.x + CGFloat(n) * rx * 1.12, y: c.y)
            star(ctx, center: pc, rx: rx * 0.22 + line, ry: ry * 0.28 + line, points: 8, depth: 0.25, color: .hex(p.cream))
            star(ctx, center: pc, rx: rx * 0.22, ry: ry * 0.28, points: 8, depth: 0.25, color: .hex(p.medallion))
            flower(ctx, pc, radius: short * 0.03, petals: 6, color: .hex(p.accent), center: .hex(p.field))
        }
        medallion(ctx, center: c, rx: rx, ry: ry, short: short, line: line, p: p, simple: false)
    }

    /// A layered, outlined medallion: points, a ring of dots, a pale heart with flowers, a dark core.
    private static func medallion(_ ctx: CGContext, center c: CGPoint, rx: CGFloat, ry: CGFloat, short: CGFloat, line: CGFloat,
                                  p: RugPalette, simple: Bool) {
        star(ctx, center: c, rx: rx + line * 1.2, ry: ry + line * 1.2, points: 16, depth: 0.12, color: .hex(p.cream))
        star(ctx, center: c, rx: rx, ry: ry, points: 16, depth: 0.12, color: .hex(p.medallion))
        scallops(ctx, rect: CGRect(x: c.x - rx * 0.86, y: c.y - ry * 0.86, width: rx * 1.72, height: ry * 1.72),
                 count: simple ? 28 : 40, dot: short * 0.012, color: .hex(p.accent))
        star(ctx, center: c, rx: rx * 0.72 + line, ry: ry * 0.72 + line, points: 12, depth: 0.14, color: .hex(p.accent))
        star(ctx, center: c, rx: rx * 0.72, ry: ry * 0.72, points: 12, depth: 0.14, color: .hex(p.medallionInner))
        let petals = simple ? 8 : 12
        for k in 0..<petals {
            let a = CGFloat(k) / CGFloat(petals) * .pi * 2
            let pt = CGPoint(x: c.x + cos(a) * rx * 0.5, y: c.y + sin(a) * ry * 0.5)
            flower(ctx, pt, radius: short * 0.028, petals: 5, color: .hex(p.field), center: .hex(p.accent))
        }
        star(ctx, center: c, rx: rx * 0.34 + line, ry: ry * 0.34 + line, points: 8, depth: 0.22, color: .hex(p.accent))
        star(ctx, center: c, rx: rx * 0.34, ry: ry * 0.34, points: 8, depth: 0.22, color: .hex(p.border))
        flower(ctx, c, radius: short * (simple ? 0.045 : 0.06), petals: 8, color: .hex(p.accent), center: .hex(p.field))
    }

    /// The main border: a vine winding along the band, rosettes in its bends, leaves between, a big rosette in each corner.
    private static func vineBorder(_ ctx: CGContext, outer: CGRect, band: CGFloat, line: CGFloat, p: RugPalette) {
        let r = outer.insetBy(dx: band / 2, dy: band / 2)
        let amplitude = band * 0.2
        func side(_ from: CGPoint, _ to: CGPoint) {
            let length = hypot(to.x - from.x, to.y - from.y)
            let normal = CGPoint(x: -(to.y - from.y) / length, y: (to.x - from.x) / length)
            let halfWaves = max(2, Int((length / (band * 1.05)).rounded()))
            func point(_ t: CGFloat) -> CGPoint {
                let wave = sin(t * CGFloat(halfWaves) * .pi) * amplitude
                return CGPoint(x: from.x + (to.x - from.x) * t + normal.x * wave, y: from.y + (to.y - from.y) * t + normal.y * wave)
            }
            ctx.setStrokeColor(.hex(p.accent))
            ctx.setLineWidth(line * 1.1)
            let steps = halfWaves * 16
            for s in 0...steps {
                let pt = point(CGFloat(s) / CGFloat(steps))
                s == 0 ? ctx.move(to: pt) : ctx.addLine(to: pt)
            }
            ctx.strokePath()
            for h in 0..<halfWaves {
                let tPeak = (CGFloat(h) + 0.5) / CGFloat(halfWaves)
                let pt = point(tPeak)
                let flip: CGFloat = h.isMultiple(of: 2) ? 1 : -1
                let rose = CGPoint(x: pt.x - normal.x * flip * amplitude * 0.9, y: pt.y - normal.y * flip * amplitude * 0.9)
                flower(ctx, rose, radius: band * 0.27, petals: 6, color: .hex(h.isMultiple(of: 2) ? p.borderMotif : p.cream, 0.95),
                       center: .hex(p.field))
                if h > 0 {
                    let tz = CGFloat(h) / CGFloat(halfWaves)
                    let z = point(tz)
                    let along = atan2(to.y - from.y, to.x - from.x)
                    leaf(ctx, CGPoint(x: z.x + normal.x * amplitude * 0.9, y: z.y + normal.y * amplitude * 0.9), length: band * 0.3,
                         width: band * 0.1, angle: along + .pi / 4, color: .hex(p.borderMotif, 0.8))
                    leaf(ctx, CGPoint(x: z.x - normal.x * amplitude * 0.9, y: z.y - normal.y * amplitude * 0.9), length: band * 0.3,
                         width: band * 0.1, angle: along - .pi / 4, color: .hex(p.borderMotif, 0.8))
                }
            }
        }
        side(CGPoint(x: r.minX + band * 0.5, y: r.minY), CGPoint(x: r.maxX - band * 0.5, y: r.minY))
        side(CGPoint(x: r.maxX - band * 0.5, y: r.maxY), CGPoint(x: r.minX + band * 0.5, y: r.maxY))
        side(CGPoint(x: r.minX, y: r.maxY - band * 0.5), CGPoint(x: r.minX, y: r.minY + band * 0.5))
        side(CGPoint(x: r.maxX, y: r.minY + band * 0.5), CGPoint(x: r.maxX, y: r.maxY - band * 0.5))
        for corner in [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)] {
            star(ctx, center: corner, rx: band * 0.42, ry: band * 0.42, points: 8, depth: 0.25, color: .hex(p.cream))
            flower(ctx, corner, radius: band * 0.36, petals: 8, color: .hex(p.borderMotif), center: .hex(p.medallion))
        }
    }

    /// Small dots running round a narrow guard stripe.
    private static func guardDots(_ ctx: CGContext, _ r: CGRect, spacing: CGFloat, size: CGFloat, color: CGColor) {
        var x = r.minX
        while x <= r.maxX {
            diamond(ctx, CGPoint(x: x, y: r.minY), size: size * 2, color: color)
            diamond(ctx, CGPoint(x: x, y: r.maxY), size: size * 2, color: color)
            x += spacing
        }
        var y = r.minY + spacing
        while y < r.maxY {
            diamond(ctx, CGPoint(x: r.minX, y: y), size: size * 2, color: color)
            diamond(ctx, CGPoint(x: r.maxX, y: y), size: size * 2, color: color)
            y += spacing
        }
    }

    private static func leaf(_ ctx: CGContext, _ c: CGPoint, length: CGFloat, width: CGFloat, angle: CGFloat, color: CGColor) {
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: angle)
        ctx.setFillColor(color)
        ctx.move(to: CGPoint(x: -length / 2, y: 0))
        ctx.addQuadCurve(to: CGPoint(x: length / 2, y: 0), control: CGPoint(x: 0, y: -width))
        ctx.addQuadCurve(to: CGPoint(x: -length / 2, y: 0), control: CGPoint(x: 0, y: width))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // MARK: Kilim (stepped diamonds in columns)

    private static func drawKilim(_ ctx: CGContext, _ body: CGRect, _ p: RugPalette, _ rng: inout RugRandom) {
        let short = min(body.width, body.height)
        ctx.setFillColor(.hex(p.field))
        ctx.fill(body)
        // Zigzag borders top and bottom.
        let bandH = short * 0.12
        for top in [true, false] {
            let band = CGRect(x: body.minX, y: top ? body.minY : body.maxY - bandH, width: body.width, height: bandH)
            ctx.setFillColor(.hex(p.border))
            ctx.fill(band)
            let teeth = max(6, Int(body.width / (bandH * 0.9)))
            let w = body.width / CGFloat(teeth)
            ctx.setFillColor(.hex(p.borderMotif))
            for i in 0..<teeth {
                let x = body.minX + CGFloat(i) * w
                ctx.move(to: CGPoint(x: x, y: band.midY + bandH * 0.22))
                ctx.addLine(to: CGPoint(x: x + w / 2, y: band.midY - bandH * 0.22))
                ctx.addLine(to: CGPoint(x: x + w, y: band.midY + bandH * 0.22))
                ctx.closePath()
            }
            ctx.fillPath()
        }
        // Thin stripes between the bands and the field.
        for (i, color) in [p.cream, p.medallion, p.cream].enumerated() {
            let h = short * 0.012
            let off = bandH + h * CGFloat(i) * 1.6
            ctx.setFillColor(.hex(color))
            ctx.fill(CGRect(x: body.minX, y: body.minY + off, width: body.width, height: h))
            ctx.fill(CGRect(x: body.minX, y: body.maxY - off - h, width: body.width, height: h))
        }
        // Columns of stepped diamonds.
        let inner = body.insetBy(dx: short * 0.06, dy: bandH + short * 0.06)
        let columns = max(3, Int(inner.width / (inner.height * 0.62)))
        let cw = inner.width / CGFloat(columns)
        let colors = [p.medallion, p.border, p.fieldMotif, p.cream]
        for i in 0..<columns {
            let cx = inner.minX + cw * (CGFloat(i) + 0.5)
            let color = colors[i % colors.count]
            for (k, scale) in [1.0, 0.68, 0.38].enumerated() {
                stepped(ctx, center: CGPoint(x: cx, y: inner.midY), halfW: cw * 0.42 * CGFloat(scale),
                        halfH: inner.height * 0.46 * CGFloat(scale), steps: 6,
                        color: .hex(k == 1 ? p.cream : (k == 2 ? p.accent : color)))
            }
            // Little hooks between columns.
            if i > 0 {
                let x = inner.minX + cw * CGFloat(i)
                var y = inner.minY + short * 0.05
                while y < inner.maxY {
                    diamond(ctx, CGPoint(x: x, y: y), size: short * 0.025, color: .hex(p.borderMotif, 0.9))
                    y += short * 0.08
                }
            }
        }
    }

    // MARK: Modern (quiet lines and an arc)

    private static func drawModern(_ ctx: CGContext, _ body: CGRect, _ p: RugPalette, _ rng: inout RugRandom) {
        let short = min(body.width, body.height)
        ctx.setFillColor(.hex(p.field))
        ctx.fill(body)
        ctx.setStrokeColor(.hex(p.dark, 0.35))
        ctx.setLineWidth(max(1, short * 0.008))
        ctx.stroke(body.insetBy(dx: short * 0.06, dy: short * 0.06))
        ctx.setFillColor(.hex(p.medallion, 0.85))
        ctx.fill(CGRect(x: body.minX + body.width * 0.12, y: body.minY + body.height * 0.5,
                        width: body.width * 0.34, height: body.height * 0.32))
        ctx.setFillColor(.hex(p.accent, 0.9))
        ctx.fillEllipse(in: CGRect(x: body.minX + body.width * 0.58, y: body.minY + body.height * 0.18,
                                   width: short * 0.42, height: short * 0.42))
        ctx.setStrokeColor(.hex(p.dark, 0.5))
        ctx.setLineWidth(max(1, short * 0.012))
        ctx.addArc(center: CGPoint(x: body.minX + body.width * 0.4, y: body.maxY), radius: short * 0.55,
                   startAngle: .pi, endAngle: .pi * 1.6, clockwise: false)
        ctx.strokePath()
        var x = body.minX + body.width * 0.7
        while x < body.maxX - short * 0.08 {
            ctx.move(to: CGPoint(x: x, y: body.minY + body.height * 0.62))
            ctx.addLine(to: CGPoint(x: x, y: body.maxY - short * 0.1))
            x += short * 0.035
        }
        ctx.setStrokeColor(.hex(p.dark, 0.3))
        ctx.setLineWidth(max(0.8, short * 0.005))
        ctx.strokePath()
    }

    // MARK: Shapes

    private static func flower(_ ctx: CGContext, _ c: CGPoint, radius: CGFloat, petals: Int, color: CGColor, center: CGColor) {
        ctx.setFillColor(color)
        for k in 0..<petals {
            let a = CGFloat(k) / CGFloat(petals) * .pi * 2
            ctx.saveGState()
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: a)
            ctx.fillEllipse(in: CGRect(x: radius * 0.15, y: -radius * 0.28, width: radius * 0.95, height: radius * 0.56))
            ctx.restoreGState()
        }
        ctx.setFillColor(center)
        ctx.fillEllipse(in: CGRect(x: c.x - radius * 0.3, y: c.y - radius * 0.3, width: radius * 0.6, height: radius * 0.6))
    }

    private static func diamond(_ ctx: CGContext, _ c: CGPoint, size: CGFloat, color: CGColor) {
        ctx.setFillColor(color)
        ctx.move(to: CGPoint(x: c.x, y: c.y - size / 2))
        ctx.addLine(to: CGPoint(x: c.x + size / 2, y: c.y))
        ctx.addLine(to: CGPoint(x: c.x, y: c.y + size / 2))
        ctx.addLine(to: CGPoint(x: c.x - size / 2, y: c.y))
        ctx.closePath()
        ctx.fillPath()
    }

    /// A many-pointed, softly scalloped lozenge.
    private static func star(_ ctx: CGContext, center c: CGPoint, rx: CGFloat, ry: CGFloat, points: Int, depth: CGFloat, color: CGColor) {
        ctx.setFillColor(color)
        let steps = points * 12
        for s in 0...steps {
            let a = CGFloat(s) / CGFloat(steps) * .pi * 2
            let wave = 1 - depth * (0.5 - 0.5 * cos(CGFloat(points) * a))
            // A lozenge (diamond-ish) envelope rather than a plain ellipse.
            let lozenge = 1 / pow(pow(abs(cos(a)), 1.4) + pow(abs(sin(a)), 1.4), 1 / 1.4)
            let pt = CGPoint(x: c.x + cos(a) * rx * wave * lozenge, y: c.y + sin(a) * ry * wave * lozenge)
            s == 0 ? ctx.move(to: pt) : ctx.addLine(to: pt)
        }
        ctx.closePath()
        ctx.fillPath()
    }

    private static func scallops(_ ctx: CGContext, rect: CGRect, count: Int, dot: CGFloat, color: CGColor) {
        ctx.setFillColor(color)
        for k in 0..<count {
            let a = CGFloat(k) / CGFloat(count) * .pi * 2
            let pt = CGPoint(x: rect.midX + cos(a) * rect.width / 2, y: rect.midY + sin(a) * rect.height / 2)
            ctx.fillEllipse(in: CGRect(x: pt.x - dot, y: pt.y - dot, width: dot * 2, height: dot * 2))
        }
    }

    private static func stepped(_ ctx: CGContext, center c: CGPoint, halfW: CGFloat, halfH: CGFloat, steps: Int, color: CGColor) {
        ctx.setFillColor(color)
        for i in 0..<steps {
            let t = CGFloat(i) / CGFloat(steps)
            let w = halfW * (1 - t)
            let h = halfH / CGFloat(steps)
            ctx.fill(CGRect(x: c.x - w, y: c.y - h * CGFloat(i + 1), width: w * 2, height: h))
            ctx.fill(CGRect(x: c.x - w, y: c.y + h * CGFloat(i), width: w * 2, height: h))
        }
    }
}

/// Small deterministic generator so a pattern looks the same every time it's drawn.
struct RugRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed }
    mutating func next(_ lo: Double, _ hi: Double) -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let unit = Double(state >> 11) / Double(1 << 53)
        return lo + (hi - lo) * unit
    }
}
