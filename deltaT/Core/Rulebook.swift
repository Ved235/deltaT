import SwiftUI

enum WireColor: Int, CaseIterable {
    case red, blue, yellow, green, white, purple
    var name: String { String(describing: self).uppercased() }
    var color: Color {
        [Theme.red, Color(hex: 0x4F7DF5), Theme.amber, Theme.green, Theme.snow, Theme.violet][rawValue]
    }
}

enum ShieldColor: Int, CaseIterable {
    case red, blue, amber, green
    var name: String { String(describing: self).uppercased() }
    var color: Color { [Theme.red, Color(hex: 0x4F7DF5), Theme.amber, Theme.green][rawValue] }
}

struct Wire: Hashable { let color: WireColor; let label: Int }
let labels = ["A", "B", "C"]
let numerals = ["I", "II", "III"]

struct Constellation { let name: String; let planet: String; let stars: [CGPoint] }

/// Everything Mission Control's manual knows. Seeded, so it changes every mission.
struct Rulebook {
    static let earthMorse = [".-", "-...", "-.-.", "-..", ".", "..-.", "--.", "....", "..", ".---", "-.-", ".-..", "--",
                             "-.", "---", ".--.", "--.-", ".-.", "...", "-", "..-", "...-", ".--", "-..-", "-.--", "--.."]
    static let words = ["ORBIT", "NOVA", "COMET", "PULSE", "QUARK", "LUNAR", "VENUS", "SOLAR", "ASTRO", "PHASE",
                        "DRIFT", "SIGMA", "GAMMA", "OMEGA", "NEXUS", "VOID", "FLUX", "HALO", "ZENITH", "WARP"]
    static let glyphPool = ["flame.fill", "drop.fill", "bolt.fill", "moon.fill", "leaf.fill", "star.fill", "eye.fill",
                            "hand.raised.fill", "key.fill", "crown.fill", "bell.fill", "ant.fill", "ladybug.fill",
                            "fish.fill", "bird.fill", "tortoise.fill", "hare.fill", "atom", "hurricane", "snowflake"]
    static let starNames = ["ARGENT", "KESTREL", "LYRAX", "ORRIN", "PHAELA", "SOLKA", "TAVIR", "VEXOR", "ZEPHRA", "CORVIN"]
    static let planets = ["KEPLA", "VOSS", "ELYSIA", "DRAX", "NOVAKIN", "OSSIRA", "PELL", "THARSIS"]

    let morse: [(letter: Character, code: String)]  // A…Z, scrambled codes
    let wires: [[WireColor]]                        // [left colour][left label] → right colour
    let glyphOrder: [String]                        // master sequence of 16
    let shields: [[[Int]]]                          // [light][colour] → hex cells 1…7
    let constellations: [Constellation]

    init(seed: UInt64) {
        var rng = SeededRNG(state: seed)
        let codes = Self.earthMorse.shuffled(using: &rng)
        morse = zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ", codes).map { ($0, $1) }
        wires = WireColor.allCases.map { _ in (0..<3).map { _ in WireColor.allCases.randomElement(using: &rng)! } }
        glyphOrder = Array(Self.glyphPool.shuffled(using: &rng).prefix(16))
        shields = (0..<3).map { _ in
            (0..<4).map { _ in
                let count = Int.random(in: 1...3, using: &rng)
                return Array((1...7).shuffled(using: &rng).prefix(count)).sorted()
            }
        }
        let names = Self.starNames.shuffled(using: &rng), planets = Self.planets.shuffled(using: &rng)
        constellations = (0..<8).map { Constellation(name: names[$0], planet: planets[$0], stars: Self.pattern(&rng)) }
    }

    func code(_ letter: Character) -> String { morse.first { $0.letter == letter }?.code ?? "" }

    static func pattern(_ rng: inout SeededRNG, count: Int = 5, gap: CGFloat = 0.22) -> [CGPoint] {
        var pts: [CGPoint] = [], tries = 0
        while pts.count < count, tries < 500 {
            tries += 1
            let p = CGPoint(x: .random(in: 0.1...0.9, using: &rng), y: .random(in: 0.1...0.9, using: &rng))
            let minGap = tries > 300 ? gap * 0.5 : gap
            if pts.allSatisfy({ hypot($0.x - p.x, $0.y - p.y) > minGap }) { pts.append(p) }
        }
        return pts
    }
}

/// The astronaut's concrete bomb. Only ever built on the astronaut phone.
struct Bomb {
    let word: String, wordCodes: [String]
    let left: [Wire], right: [Wire], wiring: [Int]       // wiring[i] = right index for left i
    let glyphs: [String], glyphAnswer: [String]
    let lights: [ShieldColor], shieldAnswer: Set<Int>
    let stars: [CGPoint], starTurns: Int, noise: [CGPoint], planets: [String], planetAnswer: String

    init(rules: Rulebook, seed: UInt64) {
        var rng = SeededRNG(state: seed ^ 0xC0FF_EE00_D15E_A5E5)
        word = Rulebook.words.randomElement(using: &rng)!
        wordCodes = word.map(rules.code)

        var l: [Wire] = [], targets: [WireColor] = []
        repeat {
            let colors = WireColor.allCases.shuffled(using: &rng).prefix(3)
            let tags = [0, 1, 2].shuffled(using: &rng)
            l = zip(colors, tags).map { Wire(color: $0, label: $1) }
            targets = l.map { rules.wires[$0.color.rawValue][$0.label] }
        } while Set(targets).count < 3
        let rColors = targets.shuffled(using: &rng), rTags = [0, 1, 2].shuffled(using: &rng)
        let r = zip(rColors, rTags).map { Wire(color: $0, label: $1) }
        left = l
        right = r
        wiring = targets.map { t in r.firstIndex { $0.color == t }! }

        let picks = Array(rules.glyphOrder.shuffled(using: &rng).prefix(6))
        glyphs = picks
        glyphAnswer = picks.sorted { rules.glyphOrder.firstIndex(of: $0)! < rules.glyphOrder.firstIndex(of: $1)! }

        var lit: [ShieldColor] = [], cells = Set<Int>()
        repeat {
            lit = (0..<3).map { _ in ShieldColor.allCases.randomElement(using: &rng)! }
            cells = []
            for (i, c) in lit.enumerated() {
                for h in rules.shields[i][c.rawValue] { if !cells.insert(h).inserted { cells.remove(h) } }  // odd count = primed
            }
        } while cells.isEmpty
        lights = lit
        shieldAnswer = cells

        let pick = Int.random(in: 0..<rules.constellations.count, using: &rng)
        let target = rules.constellations[pick]
        stars = target.stars
        starTurns = Int.random(in: 0...3, using: &rng)
        noise = Rulebook.pattern(&rng, count: 14, gap: 0.08).map { CGPoint(x: ($0.x - 0.1) * 1.25, y: ($0.y - 0.1) * 1.25) }
        planetAnswer = target.planet
        let decoys = rules.constellations.map(\.planet).filter { $0 != target.planet }.shuffled(using: &rng).prefix(3)
        planets = ([target.planet] + decoys).shuffled(using: &rng)
    }
}
