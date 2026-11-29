import SwiftUI

/// Smallest glitchable unit of the manual: a word, table cell, glyph or drawing.
struct Tok: Identifiable {
    enum Kind {
        case word(String, Color? = nil)
        case glyph(Int, String)
        case morse(Character, String)
        case stars([CGPoint])
        case swatch(WireColor)
        case planet(String)
    }
    let id: Int
    let kind: Kind
}

enum Block {
    case text([Tok])
    case grid(header: [String], cols: Int, toks: [Tok])
    case cards([[Tok]])
    case hexKey
}

struct Page: Identifiable {
    let id: Int
    let tag: String, title: String, icon: String
    let blocks: [Block]
    let range: Range<Int>          // token ids on this page, for the glitch field
    let searchText: String
}

/// Mission Control's manual, generated from the seeded rulebook.
struct Manual {
    let pages: [Page]

    init(rules r: Rulebook) {
        let b = Builder()
        b.page("§0", "BRIEFING", "book.closed.fill", keys: "help rules strikes distance range dilation") {
            b.text("The astronaut aboard CELESTIAL carries a singularity charge sealed by five locks. Each lock is a console in a different room.")
            b.text("You cannot see the ship. The astronaut cannot see this manual. Talk to each other.")
            b.text("Every wrong input is a strike. Strikes are shared by all consoles. Three strikes overload the charge.")
            b.text("RANGE PROTOCOL: the distance between your two terminals sets the ship's velocity. Farther apart, the ship nears light speed and its clock slows, buying the astronaut time. The price is signal decay: words in this manual corrupt into noise and back. Close together the manual is clear, but the charge clock runs fast, and huddled side by side it races at triple speed. Only at medium range does it keep true time.")
            b.text("LOCK INDEX: §1 COMMS stellar morse. §2 ELECTRICAL wiring bus. §3 REACTOR manifold seals. §4 SHIELDS hex priming. §5 NAVIGATION star chart.")
        }
        b.page("§1", "COMMS · STELLAR MORSE", Module.comms.icon, keys: "morse code dots dashes letters transmission word align point") {
            b.text("The comms console shows a transmission of pulses grouped into numbered letters. Short pulses are dots, long pulses are dashes.")
            b.text("CELESTIAL does not use Earth morse. Decode every group with the stellar alphabet below only, then point both terminals roughly toward each other while the astronaut presses transmit.")
            b.add(.grid(header: [], cols: 2, toks: r.morse.map { b.tok(.morse($0.letter, $0.code)) }))
        }
        b.page("§2", "ELECTRICAL · WIRING BUS", Module.electrical.icon, keys: "wires colours colors labels connect red blue yellow green white purple") {
            b.text("Three wires leave the left bus and three sockets wait on the right. Every wire carries a colour and a letter tag.")
            b.text("For each left wire find its colour row and tag column. The cell names the colour of the right socket it must reach. Right-side tags are decoys.")
            var toks: [Tok] = []
            for c in WireColor.allCases {
                toks.append(b.tok(.swatch(c)))
                toks += r.wires[c.rawValue].map { b.tok(.word($0.name, $0.color)) }
            }
            b.add(.grid(header: ["LEFT", "A", "B", "C"], cols: 4, toks: toks))
            b.text("Seal the panel only once all three wires are connected.")
        }
        b.page("§3", "REACTOR · MANIFOLD SEALS", Module.reactor.icon, keys: "glyphs symbols order sequence press") {
            b.text("The reactor shows six sealed glyphs. Release them in the order they appear in the master sequence, lowest number first.")
            b.text("A wrong press resets every seal and costs a strike.")
            b.add(.grid(header: [], cols: 4, toks: r.glyphOrder.enumerated().map { b.tok(.glyph($0.offset + 1, $0.element)) }))
        }
        b.page("§4", "SHIELDS · HEX PRIMING", Module.shields.icon, keys: "hexagon cells lights prime toggle odd") {
            b.text("The shield array has seven hexagonal cells and three status lights, numbered I, II, III from left to right. Cells are numbered as below.")
            b.add(.hexKey)
            b.text("Look up every light by its number and colour. Combine the three lists. A cell listed an odd number of times must be primed; every other cell stays dark.")
            var toks: [Tok] = []
            for i in 0..<3 {
                toks.append(b.tok(.word(numerals[i])))
                toks += r.shields[i].map { b.tok(.word($0.map(String.init).joined(separator: "·"))) }
            }
            b.add(.grid(header: ["", "RED", "BLUE", "AMBER", "GREEN"], cols: 5, toks: toks))
        }
        b.page("§5", "NAVIGATION · STAR CHART", Module.navigation.icon, keys: "constellation stars planet destination shape rotate") {
            b.text("The chart shows one constellation among faint background stars. Bright joined stars form the pattern.")
            b.text("Charts may arrive rotated by any quarter turn. Match the shape, then lock the listed destination.")
            b.add(.cards(r.constellations.map { [b.tok(.stars($0.stars)), b.tok(.word($0.name)), b.tok(.planet($0.planet))] }))
        }
        pages = b.pages
    }

    private final class Builder {
        private(set) var pages: [Page] = []
        private var next = 0, blocks: [Block] = [], search = ""

        func tok(_ k: Tok.Kind) -> Tok {
            defer { next += 1 }
            switch k {
            case .word(let w, _), .planet(let w): search += " " + w
            default: break
            }
            return Tok(id: next, kind: k)
        }
        func text(_ s: String) { blocks.append(.text(s.split(separator: " ").map { tok(.word(String($0))) })) }
        func add(_ b: Block) { blocks.append(b) }
        func page(_ tag: String, _ title: String, _ icon: String, keys: String, _ build: () -> Void) {
            let start = next
            blocks = []
            search = "\(tag) \(title) \(keys)"
            build()
            pages.append(Page(id: pages.count, tag: tag, title: title, icon: icon, blocks: blocks, range: start..<next,
                              searchText: search.lowercased()))
        }
    }
}

/// Picks random manual tokens to scramble for 1–2 s; the share scrambled scales with distance.
@Observable final class GlitchField {
    private(set) var glitched: Set<Int> = []
    private(set) var frame: UInt64 = 0      // advances while anything is glitched; reseeds the noise
    @ObservationIgnored private var until: [Int: Date] = [:]

    func reset() {
        until.removeAll()
        if !glitched.isEmpty { glitched = [] }
        frame = 0
    }

    func tick(range: Range<Int>, fraction: Double) {
        if fraction <= 0.001 && until.isEmpty {
            if !glitched.isEmpty { glitched = [] }
            return
        }
        let now = Date()
        until = until.filter { $0.value > now && range.contains($0.key) }
        let target = range.isEmpty ? 0 : min(Int((Double(range.count) * fraction).rounded()), range.count)
        var tries = 0
        while until.count < target, tries < 400 {
            let id = Int.random(in: range)
            if until[id] == nil { until[id] = now.addingTimeInterval(.random(in: Tuning.glitchLife)) }
            tries += 1
        }
        let s = Set(until.keys)
        if s != glitched { glitched = s }
        if !s.isEmpty { frame &+= 1 }
    }
}
