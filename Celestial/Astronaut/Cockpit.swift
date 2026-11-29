import SwiftUI

// MARK: - 3D maths

/// Cockpit space, in metres: pilot's eye at the origin, x right, y up, z forward.
struct V3 {
    var x, y, z: Double
    static func + (a: V3, b: V3) -> V3 { V3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func - (a: V3, b: V3) -> V3 { V3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    static func * (a: V3, k: Double) -> V3 { V3(x: a.x * k, y: a.y * k, z: a.z * k) }
    func dot(_ b: V3) -> Double { x * b.x + y * b.y + z * b.z }
    var len: Double { dot(self).squareRoot() }
    var unit: V3 { let l = len; return l > 0 ? self * (1 / l) : self }
    func at(y: Double) -> V3 { V3(x: x, y: y, z: z) }
}

/// The pilot's head: turns in place (yaw, then pitch) and projects with a pinhole lens.
struct Camera {
    var yaw: Double
    var pitch: Double
    var size: CGSize
    static let hfov = 86 * Double.pi / 180

    var f: Double { Double(size.width) / 2 / tan(Self.hfov / 2) }

    func view(_ p: V3) -> V3 {
        let x1 = p.x * cos(yaw) - p.z * sin(yaw), z1 = p.x * sin(yaw) + p.z * cos(yaw)
        return V3(x: x1, y: p.y * cos(pitch) - z1 * sin(pitch), z: p.y * sin(pitch) + z1 * cos(pitch))
    }

    func screen(_ c: V3) -> CGPoint {
        CGPoint(x: Double(size.width) / 2 + f * c.x / c.z, y: Double(size.height) / 2 - f * c.y / c.z)
    }

    func project(_ p: V3) -> CGPoint? {
        let c = view(p)
        return c.z > 0.05 ? screen(c) : nil
    }
}

/// Planar quad in cockpit space, corners clockwise from top-left as seen by the pilot.
struct Quad {
    var tl, tr, br, bl: V3
    var corners: [V3] { [tl, tr, br, bl] }
    /// Local layout size of the view drawn on this quad.
    var size: CGSize { CGSize(width: (tr - tl).len * Cockpit.ppm, height: (bl - tl).len * Cockpit.ppm) }
    var center: V3 { (tl + tr + br + bl) * 0.25 }

    func point(_ s: Double, _ t: Double) -> V3 {
        let top = tl + (tr - tl) * s, bottom = bl + (br - bl) * s
        return top + (bottom - top) * t
    }

    /// Rectangular sub-panel w × h metres centred at (s, t), aligned with the top edge.
    func panel(at s: Double, _ t: Double, w: Double, h: Double) -> Quad {
        let c = point(s, t), ex = (tr - tl).unit
        var down = (bl + br) * 0.5 - (tl + tr) * 0.5
        down = (down - ex * down.dot(ex)).unit
        let hx = ex * (w / 2), hy = down * (h / 2)
        return Quad(tl: c - hx - hy, tr: c + hx - hy, br: c + hx + hy, bl: c - hx + hy)
    }

    /// On-screen polygon, or nil when a corner is behind the eye or the quad is entirely off screen.
    func polygon(_ cam: Camera) -> [CGPoint]? {
        var pts: [CGPoint] = []
        for c in corners {
            let v = cam.view(c)
            guard v.z > 0.08 else { return nil }
            pts.append(cam.screen(v))
        }
        let w = cam.size.width, h = cam.size.height, m: CGFloat = 4
        if pts.allSatisfy({ $0.x < -m }) || pts.allSatisfy({ $0.x > w + m }) || pts.allSatisfy({ $0.y < -m }) || pts.allSatisfy({ $0.y > h + m }) { return nil }
        return pts
    }

    /// Exact perspective map from the local view rect onto the projected quad (square-to-quad homography).
    func transform(_ cam: Camera) -> ProjectionTransform? {
        guard let p = polygon(cam) else { return nil }
        let s = size
        let x0 = Double(p[0].x), y0 = Double(p[0].y), x1 = Double(p[1].x), y1 = Double(p[1].y)
        let x2 = Double(p[2].x), y2 = Double(p[2].y), x3 = Double(p[3].x), y3 = Double(p[3].y)
        let dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3
        let dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3
        let den = dx1 * dy2 - dx2 * dy1
        guard abs(den) > 1e-9 else { return nil }
        let g = (dx3 * dy2 - dx2 * dy3) / den, h = (dx1 * dy3 - dx3 * dy1) / den
        let a = x1 - x0 + g * x1, b = x3 - x0 + h * x3, d = y1 - y0 + g * y1, e = y3 - y0 + h * y3
        let w = Double(s.width), hh = Double(s.height)
        var t = ProjectionTransform()
        t.m11 = a / w; t.m12 = d / w; t.m13 = g / w
        t.m21 = b / hh; t.m22 = e / hh; t.m23 = h / hh
        t.m31 = x0; t.m32 = y0; t.m33 = 1
        return t
    }
}

extension Array where Element == CGPoint {
    /// Point-in-convex-polygon, either winding.
    func contains(_ p: CGPoint) -> Bool {
        var sign = 0.0
        for i in indices {
            let a = self[i], b = self[(i + 1) % count]
            let c = Double((b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x))
            if c != 0 {
                if sign == 0 { sign = c } else if (c > 0) != (sign > 0) { return false }
            }
        }
        return true
    }
}

// MARK: - Layout

/// The flight deck: a polygonal ring of window bays around the pilot. Each bay (column) stacks, top to
/// bottom: roof, window, glare-shield top, glare-shield lip, slanted instrument face, lower body.
/// Every bay spans under 60° so a bay is culled only once it is fully off screen.
enum Cockpit {
    static let ppm: CGFloat = 440                    // local view points per metre
    static let sill = -0.20, top = 0.80, roofY = 1.06
    static let lipDepth = 0.30, lipY = -0.30, faceDepth = 0.70, faceY = -0.66, lowerDepth = 0.84, floorY = -1.35
    static let yawLimit = 40 * Double.pi / 180
    static let pitchRange = (-15 * Double.pi / 180)...(5 * Double.pi / 180)
    static let restPitch = -6 * Double.pi / 180

    /// Bay boundaries: azimuth (degrees, + right) and horizontal radius of the window sill.
    private static let ring: [(az: Double, r: Double)] = [(-86, 1.62), (-58, 1.78), (-28, 2.12), (28, 2.12), (58, 1.78), (86, 1.62)]
    static let base: [V3] = ring.map { V3(x: sin($0.az * .pi / 180) * $0.r, y: 0, z: cos($0.az * .pi / 180) * $0.r) }
    private static let edges: [V3] = (0..<base.count - 1).map { (base[$0 + 1] - base[$0]).unit }
    private static let normals: [V3] = edges.map { V3(x: $0.z, y: 0, z: -$0.x) }     // horizontal, toward the pilot

    /// Ring pulled toward the pilot by `d` metres with mitred corners, so neighbouring bays share edges.
    static func ring(_ d: Double, y: Double) -> [V3] {
        base.indices.map { k in
            let n: V3, along: V3
            if k == 0 { n = normals[0]; along = n } else if k == base.count - 1 { n = normals[k - 1]; along = n }
            else { n = (normals[k - 1] + normals[k]).unit; along = normals[k] }
            return (base[k] + n * (d / n.dot(along))).at(y: y)
        }
    }

    struct Bay {
        let index: Int
        let window, header, sillTrim, roof, lipTop, lipFace, face, lower: Quad
    }

    static let bays: [Bay] = {
        let w0 = ring(0, y: 0), r3 = ring(lipDepth, y: 0), r7 = ring(faceDepth, y: 0), r8 = ring(lowerDepth, y: 0), rr = ring(0.8, y: 0)
        return (0..<base.count - 1).map { i in
            let j = i + 1
            return Bay(
                index: i,
                window: Quad(tl: w0[i].at(y: top), tr: w0[j].at(y: top), br: w0[j].at(y: sill), bl: w0[i].at(y: sill)),
                header: Quad(tl: w0[i].at(y: top), tr: w0[j].at(y: top), br: w0[j].at(y: top - 0.05), bl: w0[i].at(y: top - 0.05)),
                sillTrim: Quad(tl: w0[i].at(y: sill + 0.035), tr: w0[j].at(y: sill + 0.035), br: w0[j].at(y: sill), bl: w0[i].at(y: sill)),
                roof: Quad(tl: rr[i].at(y: roofY), tr: rr[j].at(y: roofY), br: w0[j].at(y: top), bl: w0[i].at(y: top)),
                lipTop: Quad(tl: w0[i].at(y: sill), tr: w0[j].at(y: sill), br: r3[j].at(y: sill), bl: r3[i].at(y: sill)),
                lipFace: Quad(tl: r3[i].at(y: sill), tr: r3[j].at(y: sill), br: r3[j].at(y: lipY), bl: r3[i].at(y: lipY)),
                face: Quad(tl: r3[i].at(y: lipY), tr: r3[j].at(y: lipY), br: r7[j].at(y: faceY), bl: r7[i].at(y: faceY)),
                lower: Quad(tl: r7[i].at(y: faceY), tr: r7[j].at(y: faceY), br: r8[j].at(y: floorY), bl: r8[i].at(y: floorY)))
        }
    }()

    /// Window struts at each bay boundary, slightly in front of the glass.
    static let pillars: [Quad] = base.indices.map { k in
        let t: V3 = k == 0 ? edges[0] : k == base.count - 1 ? edges[k - 1] : (edges[k - 1] + edges[k]).unit
        let n: V3 = k == 0 ? normals[0] : k == base.count - 1 ? normals[k - 1] : (normals[k - 1] + normals[k]).unit
        let c = base[k] + n * 0.02, hw = t * 0.04
        return Quad(tl: (c - hw).at(y: top + 0.02), tr: (c + hw).at(y: top + 0.02), br: (c + hw).at(y: sill), bl: (c - hw).at(y: sill))
    }

    /// Bays: 0 left side, 1 left wing, 2 centre, 3 right wing, 4 right side.
    static let stations: [(station: Station, quad: Quad)] = [
        (.module(.reactor), bays[0].face.panel(at: 0.5, 0.47, w: 0.50, h: 0.30)),
        (.module(.electrical), bays[1].face.panel(at: 0.5, 0.47, w: 0.56, h: 0.30)),
        (.module(.navigation), bays[2].face.panel(at: 0.17, 0.47, w: 0.34, h: 0.30)),
        (.core, bays[2].face.panel(at: 0.5, 0.47, w: 0.42, h: 0.30)),
        (.module(.comms), bays[2].face.panel(at: 0.83, 0.47, w: 0.34, h: 0.30)),
        (.module(.shields), bays[3].face.panel(at: 0.5, 0.47, w: 0.56, h: 0.30)),
    ]
    static let intercom = bays[4].face.panel(at: 0.5, 0.47, w: 0.50, h: 0.30)

    /// Azimuth of a station, radians (+ right), for the off-screen hints.
    static func azimuth(_ q: Quad) -> Double { atan2(q.center.x, q.center.z) }

    static func clampYaw(_ y: Double) -> Double { min(max(y, -yawLimit), yawLimit) }
    static func clampPitch(_ p: Double) -> Double { min(max(p, pitchRange.lowerBound), pitchRange.upperBound) }
}

// MARK: - Scene

/// The rendered flight deck for one head direction. Animatable, so flick-to-look glides.
struct CockpitScene: View, Animatable {
    let ship: Ship
    let beta: Double
    var yaw: Double
    var pitch: Double
    let size: CGSize
    let pressed: Station?

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(yaw, pitch) }
        set { yaw = newValue.first; pitch = newValue.second }
    }

    var body: some View {
        let cam = Camera(yaw: yaw, pitch: pitch, size: size)
        let k = beta / Tuning.maxBeta                                    // 0...1 red-shift amount
        let starlight = Color(hex: 0x9FC4FF).mixed(Color(hex: 0xFF5A3C), k * 0.8)
        ZStack(alignment: .topLeading) {
            Starfield(ship: ship, cam: cam, beta: beta)
            ForEach(Cockpit.bays, id: \.index) { bay in
                surface(bay.window, cam) { Glass(light: starlight) }
                surface(bay.roof, cam) { Plating(kind: .roof, bay: bay.index, light: starlight) }
                surface(bay.header, cam) { Plating(kind: .trim, bay: bay.index, light: starlight) }
                surface(bay.sillTrim, cam) { Plating(kind: .trim, bay: bay.index, light: starlight) }
                surface(bay.lipTop, cam) { Plating(kind: .lipTop, bay: bay.index, light: starlight) }
                surface(bay.lipFace, cam) {
                    if bay.index == 2 { Annunciator(ship: ship) } else { Plating(kind: .lipFace, bay: bay.index, light: starlight) }
                }
                surface(bay.face, cam) { Plating(kind: .face, bay: bay.index, light: starlight) }
                surface(bay.lower, cam) { Plating(kind: .lower, bay: bay.index, light: starlight) }
            }
            ForEach(Cockpit.pillars.indices, id: \.self) { i in
                surface(Cockpit.pillars[i], cam) { Plating(kind: .pillar, bay: i, light: starlight) }
            }
            ForEach(Cockpit.stations, id: \.station) { s in
                surface(s.quad, cam) { StationPanel(station: s.station, ship: ship, pressed: pressed == s.station) }
            }
            surface(Cockpit.intercom, cam) { IntercomPanel(ship: ship, beta: beta) }
            Lighting(cam: cam, ship: ship)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .allowsHitTesting(false)
    }

    @ViewBuilder private func surface<C: View>(_ q: Quad, _ cam: Camera, @ViewBuilder _ content: () -> C) -> some View {
        if let t = q.transform(cam) {
            let s = q.size
            content().frame(width: s.width, height: s.height).projectionEffect(t)
        }
    }
}

/// Drag to look around (clamped arc), tap a panel to open it.
struct CockpitView: View {
    let ship: Ship
    let beta: Double
    @Binding var yaw: Double
    @Binding var pitch: Double
    var onLook: () -> Void = {}
    @State private var grab: (yaw: Double, pitch: Double)?
    @State private var dragging = false
    @State private var pressed: Station?

    var body: some View {
        GeometryReader { g in
            let cam = Camera(yaw: yaw, pitch: pitch, size: g.size)
            CockpitScene(ship: ship, beta: beta, yaw: yaw, pitch: pitch, size: g.size, pressed: pressed)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            if grab == nil {
                                grab = (yaw, pitch)
                                pressed = hit(v.startLocation, cam)
                                if pressed != nil { Sound.play(.tap) }
                            }
                            if !dragging, hypot(v.translation.width, v.translation.height) > 8 { dragging = true; pressed = nil; onLook() }
                            guard dragging, let grab else { return }
                            yaw = rubber(grab.yaw - Double(v.translation.width) / cam.f, -Cockpit.yawLimit...Cockpit.yawLimit)
                            pitch = rubber(grab.pitch + Double(v.translation.height) / cam.f, Cockpit.pitchRange)
                        }
                        .onEnded { v in
                            if dragging {
                                let fling = Double(v.predictedEndTranslation.width - v.translation.width) / cam.f * 0.5
                                let flingY = Double(v.predictedEndTranslation.height - v.translation.height) / cam.f * 0.5
                                withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) {
                                    yaw = Cockpit.clampYaw(yaw - fling)
                                    pitch = Cockpit.clampPitch(pitch + flingY)
                                }
                            } else if let s = hit(v.location, cam), s == pressed {
                                ship.use(s)
                            }
                            grab = nil; dragging = false
                            withAnimation(.easeOut(duration: 0.2)) { pressed = nil }
                        }
                )
                .overlay { OffscreenHints(ship: ship, cam: cam) }
        }
        .sensoryFeedback(.selection, trigger: pressed)
    }

    private func hit(_ p: CGPoint, _ cam: Camera) -> Station? {
        Cockpit.stations.first { $0.quad.polygon(cam)?.contains(p) == true }?.station
    }

    /// Past the limit the view keeps following the finger at a third of the speed, then springs back.
    private func rubber(_ v: Double, _ r: ClosedRange<Double>) -> Double {
        v < r.lowerBound ? r.lowerBound + (v - r.lowerBound) * 0.3 : v > r.upperBound ? r.upperBound + (v - r.upperBound) * 0.3 : v
    }
}

/// Red warning chevrons at the screen edges when an unsealed panel is out of view that way.
private struct OffscreenHints: View {
    let ship: Ship
    let cam: Camera

    var body: some View {
        let half = Camera.hfov / 2 - 0.05
        let rel = Cockpit.stations.compactMap { s -> Double? in
            if case .module(let m) = s.station, ship.solved.contains(m) { return nil }
            if s.station == .core { return nil }
            return Cockpit.azimuth(s.quad) - cam.yaw
        }
        let left = rel.filter { $0 < -half }.count, right = rel.filter { $0 > half }.count
        HStack {
            hint(left, "chevron.left").opacity(left > 0 ? 1 : 0)
            Spacer()
            hint(right, "chevron.right").opacity(right > 0 ? 1 : 0)
        }
        .padding(.horizontal, 6)
        .padding(.top, cam.size.height * 0.25)
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.25), value: left)
        .animation(.easeInOut(duration: 0.25), value: right)
    }

    private func hint(_ n: Int, _ chevron: String) -> some View {
        VStack(spacing: 3) {
            WarningSign(size: 18)
            Image(systemName: chevron).font(.system(size: 16, weight: .heavy)).foregroundStyle(Theme.red).glow(Theme.red, 5)
        }
    }
}

// MARK: - Space outside

/// Stars in 3D beyond the glass. They stream past at a speed set by β, stretch into motion-blur streaks
/// and red-shift (white → amber → deep red) as the ship nears light speed.
private struct Starfield: View {
    let ship: Ship
    let cam: Camera
    let beta: Double

    private struct Star { let x, y, z0, r, g, b, mag: Double }
    private static let depth = 46.0
    private static let stars: [Star] = {
        var rng = SeededRNG(state: 7)
        return (0..<300).map { _ in
            let tone = Double.random(in: 0...1, using: &rng)
            let c: (Double, Double, Double) = tone < 0.22 ? (0.72, 0.84, 1) : tone > 0.85 ? (1, 0.86, 0.66) : (0.94, 0.96, 1)
            return Star(x: .random(in: -16...16, using: &rng), y: .random(in: -8...12, using: &rng), z0: .random(in: 0...depth, using: &rng),
                        r: c.0, g: c.1, b: c.2, mag: .random(in: 0.35...1, using: &rng))
        }
    }()

    var body: some View {
        let travel = ship.travel, t = ship.time
        let k = beta / Tuning.maxBeta, v = 0.4 + 75 * beta * beta
        let ahead = cam.project(V3(x: 0, y: 0, z: 100)) ?? CGPoint(x: cam.size.width / 2, y: cam.size.height / 2)
        let streak = 0.015 + 0.05 * v
        Canvas { ctx, size in
            let full = Path(CGRect(origin: .zero, size: size))
            ctx.fill(full, with: .linearGradient(Gradient(colors: [Color(hex: 0x070B18), Color(hex: 0x020306)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            // Nebula washes fixed in the sky
            for (dir, col, rad) in [(V3(x: 0.7, y: 0.45, z: 1), Theme.violet, 0.9), (V3(x: -1.1, y: 0.05, z: 1), Theme.cyan, 0.7)] {
                if let p = cam.project(dir * 100) {
                    ctx.fill(full, with: .radialGradient(Gradient(colors: [col.opacity(0.13), col.opacity(0.04), .clear]),
                                                         center: p, startRadius: 0, endRadius: cam.f * rad))
                }
            }
            // Red-shifted glow ahead as v → c
            if k > 0.05, let ahead = cam.project(V3(x: 0, y: 0, z: 100)) {
                ctx.fill(full, with: .radialGradient(Gradient(colors: [Color(hex: 0xFF4A2A).opacity(0.28 * k * k), Color(hex: 0x9A1020).opacity(0.12 * k), .clear]),
                                                     center: ahead, startRadius: 0, endRadius: cam.f * (0.5 + 0.7 * k)))
            }
            // Distant planet, shaded from the left
            if let p = cam.project(V3(x: -0.55, y: 0.2, z: 1) * 1000) {
                let r = CGFloat(cam.f * 0.09)
                let rect = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
                ctx.drawLayer { l in                    // shading and red shift land only on the sprite's own pixels
                    l.draw(l.resolve(Image("planet-3")), in: rect)
                    l.blendMode = .sourceAtop
                    l.fill(Path(rect), with: .radialGradient(Gradient(stops: [.init(color: .clear, location: 0.4), .init(color: .black.opacity(0.55), location: 0.75), .init(color: .black.opacity(0.88), location: 1)]),
                                                             center: CGPoint(x: rect.minX + r * 0.5, y: rect.minY + r * 0.45), startRadius: 0, endRadius: r * 1.9))
                    l.fill(Path(rect), with: .color(Color(hex: 0xFF3B2A).opacity(0.35 * k)))
                }
            }
            // Stars
            var glow = ctx
            glow.blendMode = .plusLighter
            for (i, s) in Self.stars.enumerated() {
                var z = (s.z0 - travel).truncatingRemainder(dividingBy: Self.depth)
                if z < 0 { z += Self.depth }
                z += 0.5
                let head = cam.view(V3(x: s.x, y: s.y, z: z))
                guard head.z > 0.1 else { continue }
                let hp = cam.screen(head)
                guard hp.x > -40, hp.x < size.width + 40, hp.y > -40, hp.y < size.height + 40 else { continue }
                let near = min(1, 7 / z)
                var bright = s.mag * (0.35 + 0.65 * near)
                if k < 0.2 { bright *= 0.75 + 0.25 * sin(t * 2.3 + Double(i)) }
                // Red shift: the head warms toward amber, the tail burns deep red
                let hr = s.r + (1 - s.r) * k, hg = s.g * (1 - 0.55 * k), hb = s.b * (1 - 0.8 * k)
                let headColor = Color(red: hr, green: hg, blue: hb)
                let tail = cam.view(V3(x: s.x, y: s.y, z: z + streak))
                let tp = tail.z > 0.1 ? cam.screen(tail) : hp
                let len = hypot(hp.x - tp.x, hp.y - tp.y)
                let width = CGFloat(0.6 + 1.7 * near * s.mag)
                if len < 2 {
                    glow.fill(Art.circle(hp, width * 0.75), with: .color(headColor.opacity(bright)))
                    if near > 0.6 && i % 3 == 0 { Art.sparkle(glow, at: hp, r: width * 3, color: headColor.opacity(0.5 * bright)) }
                } else {
                    var p = Path()
                    p.move(to: hp)
                    p.addLine(to: tp)
                    glow.stroke(p, with: .linearGradient(Gradient(colors: [headColor.opacity(bright), Color(hex: 0xE0281E).opacity(bright * (0.25 + 0.5 * k)), .clear]),
                                                         startPoint: hp, endPoint: tp),
                                style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
            }
        }
        // Manga focus lines rush in from the window frame as the ship nears c; re-drawn 12× a second.
        .colorEffect(ShaderLibrary.speedLines(.float2(ahead), .float(max(0, k - 0.25) / 0.75), .float(floor(t * 12)),
                                              .color(Color(hex: 0xFFE2D6)), .float(0.22), .float2(cam.size)))
    }
}

// MARK: - Surfaces

/// Window glass: almost invisible, with a couple of faint diagonal reflections.
private struct Glass: View {
    let light: Color
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [light.opacity(0.05), .clear, light.opacity(0.03)]), startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            for (x, w, a) in [(0.18, 0.09, 0.05), (0.31, 0.025, 0.07), (0.72, 0.05, 0.035)] {
                var p = Path()
                let x0 = size.width * x, ww = size.width * w
                p.move(to: CGPoint(x: x0, y: 0)); p.addLine(to: CGPoint(x: x0 + ww, y: 0))
                p.addLine(to: CGPoint(x: x0 + ww - size.height * 0.5, y: size.height)); p.addLine(to: CGPoint(x: x0 - size.height * 0.5, y: size.height))
                p.closeSubpath()
                ctx.fill(p, with: .color(.white.opacity(a)))
            }
        }
    }
}

/// Hull plating for each kind of cockpit surface: dark gunmetal, engraved seams, rivets, thin ink edge.
private struct Plating: View {
    enum Kind { case roof, trim, lipTop, lipFace, face, lower, pillar }
    let kind: Kind
    let bay: Int
    let light: Color

    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size), w = size.width, h = size.height
            switch kind {
            case .pillar:
                ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(hex: 0x3A4459), Color(hex: 0x1C2230), Color(hex: 0x0B0E15)]),
                                                        startPoint: .zero, endPoint: CGPoint(x: w, y: 0)))
                ctx.fill(Path(CGRect(x: 0, y: 0, width: 1.2, height: h)), with: .color(light.opacity(0.45)))
                for y in stride(from: h * 0.08, to: h, by: h / 9) { rivet(ctx, CGPoint(x: w * 0.5, y: y)) }
            case .trim:
                ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(hex: 0x252C3C), Color(hex: 0x10141D)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                ctx.fill(Path(CGRect(x: 0, y: h - 1, width: w, height: 1)), with: .color(light.opacity(0.25)))
            case .roof:
                ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(hex: 0x07090E), Color(hex: 0x121823)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                seams(ctx, size, cols: 3, rows: 2)
                if bay == 2 { overhead(ctx, size) }
                // LED strip along the window edge
                let strip = CGRect(x: w * 0.04, y: h - 7, width: w * 0.92, height: 2.5)
                ctx.fill(Path(roundedRect: strip.insetBy(dx: 0, dy: -4), cornerRadius: 4), with: .color(light.opacity(0.08)))
                ctx.fill(Path(roundedRect: strip, cornerRadius: 1.2), with: .color(light.mixed(.white, 0.6).opacity(0.75)))
            case .lipTop:
                ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(hex: 0x283246), Color(hex: 0x141924)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                for y in stride(from: CGFloat(6), to: h, by: 6) {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: w, height: 0.6)), with: .color(.black.opacity(0.35)))
                }
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: 1.4)), with: .color(light.opacity(0.5)))
            case .lipFace:
                ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(hex: 0x161B27), Color(hex: 0x0B0E15)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                let n = max(3, Int(w / 34))
                for i in 0..<n {
                    let c = CGPoint(x: w * (CGFloat(i) + 0.5) / CGFloat(n), y: h * 0.5)
                    let col = [Theme.green, Theme.cyan, Theme.amber, Theme.green][(i + bay) % 4]
                    let on = (i * 7 + bay * 3) % 5 != 0
                    ctx.fill(Art.circle(c, 2.4), with: .color(on ? col : Theme.panelHi))
                    if on { ctx.fill(Art.circle(c, 6), with: .radialGradient(Gradient(colors: [col.opacity(0.45), .clear]), center: c, startRadius: 0, endRadius: 6)) }
                }
            case .face:
                ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(hex: 0x283044), Color(hex: 0x181E2C), Color(hex: 0x0E121B)]),
                                                        startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                ctx.fill(Path(CGRect(x: 0, y: h * 0.64, width: w, height: h * 0.36)), with: .color(.black.opacity(0.18)))   // cel shadow band
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: 1)), with: .color(.white.opacity(0.16)))
                seams(ctx, size, cols: bay == 2 ? 3 : 1, rows: 1)
                switchRow(ctx, y: h * 0.9, from: w * 0.06, to: w * 0.94, h: h)
                labels(ctx, size)
                for p in [CGPoint(x: 8, y: 8), CGPoint(x: w - 8, y: 8), CGPoint(x: 8, y: h - 8), CGPoint(x: w - 8, y: h - 8)] { rivet(ctx, p) }
            case .lower:
                ctx.fill(Path(r), with: .linearGradient(Gradient(colors: [Color(hex: 0x10141D), Color(hex: 0x05070A)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
                for i in 0..<6 {
                    let y = h * 0.08 + CGFloat(i) * 9
                    let slot = Path(roundedRect: CGRect(x: w * 0.3, y: y, width: w * 0.4, height: 4), cornerRadius: 2)
                    ctx.fill(slot, with: .color(.black.opacity(0.8)))
                    ctx.fill(Path(CGRect(x: w * 0.3 + 2, y: y + 4, width: w * 0.4 - 4, height: 0.6)), with: .color(.white.opacity(0.08)))
                }
            }
            ctx.stroke(Path(r.insetBy(dx: 0.5, dy: 0.5)), with: .color(Theme.ink), lineWidth: Theme.line)
        }
        .mangaTone(spacing: 5, strength: 1, lo: 0.015, hi: 0.19)       // printed onto the 3D surface, so it foreshortens with it
    }

    private func rivet(_ ctx: GraphicsContext, _ c: CGPoint) {
        ctx.fill(Art.circle(c, 2.2), with: .linearGradient(Gradient(colors: [Color(hex: 0x5A6680), Color(hex: 0x141924)]),
                                                         startPoint: CGPoint(x: c.x - 2, y: c.y - 2), endPoint: CGPoint(x: c.x + 2, y: c.y + 2)))
        ctx.stroke(Art.circle(c, 2.2), with: .color(Theme.ink), lineWidth: 0.6)
    }

    /// Engraved panel seams: a dark cut with a hairline of light below it.
    private func seams(_ ctx: GraphicsContext, _ size: CGSize, cols: Int, rows: Int) {
        for i in 1..<max(cols, 1) {
            let x = size.width * CGFloat(i) / CGFloat(cols)
            ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.black.opacity(0.7)))
            ctx.fill(Path(CGRect(x: x + 1, y: 0, width: 0.6, height: size.height)), with: .color(.white.opacity(0.07)))
        }
        for i in 1..<max(rows, 1) + 1 where rows > 1 && i < rows {
            let y = size.height * CGFloat(i) / CGFloat(rows)
            ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.black.opacity(0.7)))
            ctx.fill(Path(CGRect(x: 0, y: y + 1, width: size.width, height: 0.6)), with: .color(.white.opacity(0.07)))
        }
    }

    /// Row of small toggle switches with status LEDs.
    private func switchRow(_ ctx: GraphicsContext, y: CGFloat, from x0: CGFloat, to x1: CGFloat, h: CGFloat) {
        let n = max(4, Int((x1 - x0) / 24))
        for i in 0..<n {
            let x = x0 + (x1 - x0) * (CGFloat(i) + 0.5) / CGFloat(n)
            let base = CGRect(x: x - 6, y: y - 5, width: 12, height: 10)
            ctx.fill(Path(roundedRect: base, cornerRadius: 2), with: .color(Color(hex: 0x0A0D14)))
            ctx.stroke(Path(roundedRect: base, cornerRadius: 2), with: .color(Theme.ink), lineWidth: 0.6)
            let up = (i * 5 + bay) % 3 != 0
            let lever = CGRect(x: x - 1.6, y: up ? y - 9 : y - 1, width: 3.2, height: 9)
            ctx.fill(Path(roundedRect: lever, cornerRadius: 1.6), with: .linearGradient(Gradient(colors: [Theme.metalHi, Theme.metal.mixed(.black, 0.4)]),
                                                                                        startPoint: CGPoint(x: lever.minX, y: 0), endPoint: CGPoint(x: lever.maxX, y: 0)))
            ctx.stroke(Path(roundedRect: lever, cornerRadius: 1.6), with: .color(Theme.ink), lineWidth: 0.5)
            let led = CGPoint(x: x, y: y - 13)
            let col = up ? (i % 4 == 1 ? Theme.amber : Theme.green) : Theme.panelHi
            ctx.fill(Art.circle(led, 1.6), with: .color(col))
        }
    }

    private func labels(_ ctx: GraphicsContext, _ size: CGSize) {
        let names = ["AUX PWR · REACTOR", "BUS A · ELECTRICAL", "FLIGHT DECK · CELESTIAL", "SHIELD ARRAY", "INTERCOM · CREW"]
        ctx.draw(Text(names[bay]).font(.system(size: 9, weight: .semibold).width(.expanded)).foregroundStyle(Color.white.opacity(0.32)),
                 at: CGPoint(x: size.width / 2, y: 11))
    }

    private func overhead(_ ctx: GraphicsContext, _ size: CGSize) {
        let w = size.width, h = size.height
        let box = CGRect(x: w * 0.3, y: h * 0.35, width: w * 0.4, height: h * 0.4)
        ctx.fill(Path(roundedRect: box, cornerRadius: 6), with: .linearGradient(Gradient(colors: [Color(hex: 0x1D2433), Color(hex: 0x0C1018)]),
                                                                              startPoint: CGPoint(x: 0, y: box.minY), endPoint: CGPoint(x: 0, y: box.maxY)))
        ctx.stroke(Path(roundedRect: box, cornerRadius: 6), with: .color(Theme.ink), lineWidth: 1)
        switchRow(ctx, y: box.midY - 6, from: box.minX + 10, to: box.maxX - 10, h: box.height)
        switchRow(ctx, y: box.midY + 22, from: box.minX + 10, to: box.maxX - 10, h: box.height)
    }
}

/// Glare-shield annunciator strip: one caution tile per lock and one for the charge.
private struct Annunciator: View {
    let ship: Ship
    var body: some View {
        let solved = ship.solved
        HStack(spacing: 6) {
            ForEach(Module.allCases) { m in tile(m.room, ok: solved.contains(m)) }
            tile("CHARGE", ok: ship.phase == .won)
        }
        .padding(.horizontal, 16).padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color(hex: 0x161B27), Color(hex: 0x090C12)], startPoint: .top, endPoint: .bottom))
        .overlay(Rectangle().strokeBorder(Theme.ink, lineWidth: Theme.line))
    }

    private func tile(_ label: String, ok: Bool) -> some View {
        HStack(spacing: 4) {
            if ok {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .black)).foregroundStyle(Theme.green).glow(Theme.green, 3)
            } else {
                WarningSign(size: 13)
            }
            Text(label).font(.system(size: 9, weight: .heavy).width(.condensed)).foregroundStyle(ok ? Theme.green.opacity(0.8) : Theme.red.mixed(.white, 0.35))
                .lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 3).fill(ok ? Theme.green.opacity(0.08) : Theme.red.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.ink, lineWidth: Theme.line))
    }
}

/// Screen-space light: glow spilling from the displays, a vignette, and a red alarm wash when time runs low.
private struct Lighting: View {
    let cam: Camera
    let ship: Ship
    var body: some View {
        let low = ship.remaining < 60 && ship.phase == .playing
        ZStack {
            Canvas { ctx, size in
                var c = ctx
                c.blendMode = .plusLighter
                for s in Cockpit.stations {
                    guard let p = cam.project(s.quad.center) else { continue }
                    let tint: Color
                    if case .module(let m) = s.station { tint = ship.solved.contains(m) ? Theme.green : StationPanel.tint(m) } else { tint = Theme.amber }
                    c.fill(Path(CGRect(origin: .zero, size: size)), with: .radialGradient(Gradient(colors: [tint.opacity(0.13), .clear]), center: p, startRadius: 0, endRadius: CGFloat(cam.f * 0.3)))
                }
                ctx.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .radialGradient(Gradient(colors: [.clear, .clear, .black.opacity(0.55)]),
                                               center: CGPoint(x: size.width / 2, y: size.height * 0.45), startRadius: 0, endRadius: size.width * 0.62))
            }
            if low {
                PhaseAnimator([false, true]) { on in Theme.red.opacity(on ? 0.12 : 0.02) } animation: { _ in .easeInOut(duration: 0.7) }
            }
        }
        .allowsHitTesting(false)
    }
}
