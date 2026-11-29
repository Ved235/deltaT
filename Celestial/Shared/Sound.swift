import AVFoundation

/// Sound for both phones, synthesised at launch: no audio files to license or bundle.
/// One-shot effects play from a small pool of players; a continuous ambience bed follows the game:
/// the Astronaut hears the drive hum climb with β, Mission Control hears static crackle as the manual decays.
final class Sound {
    static let shared = Sound()

    enum Effect: CaseIterable {
        case key, tap, toggle, open, close, strike, seal, win, lose, alarm, page
    }

    static func play(_ e: Effect) { shared.play(e) }

    var muted: Bool {
        didSet {
            UserDefaults.standard.set(muted, forKey: "soundMuted")
            engine.mainMixerNode.outputVolume = muted ? 0 : 1
        }
    }

    private let engine = AVAudioEngine()
    private let rate = 44_100.0
    private lazy var format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [Effect: AVAudioPCMBuffer] = [:]
    private let bed = Bed()
    private var started = false

    private init() {
        muted = UserDefaults.standard.bool(forKey: "soundMuted")
        for e in Effect.allCases { buffers[e] = render(e) }
    }

    // MARK: Public

    func play(_ e: Effect) {
        guard start(), !muted, let buf = buffers[e] else { return }
        let p = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        p.stop()
        p.scheduleBuffer(buf, at: nil, options: [])
        p.play()
    }

    /// Ambience targets, called from the game clock. `hum` 0...1 drive level, `pitch` ≥ 1, `crackle` 0...1.
    func ambience(hum: Double, pitch: Double, crackle: Double) {
        guard hum > 0 || crackle > 0 ? start() : started else { return }
        bed.set(hum: hum, pitch: pitch, crackle: crackle)
    }

    // MARK: Engine

    @discardableResult private func start() -> Bool {
        if started { return true }
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])   // respects the silent switch
            try AVAudioSession.sharedInstance().setActive(true)
            for _ in 0..<8 {
                let p = AVAudioPlayerNode()
                engine.attach(p)
                engine.connect(p, to: engine.mainMixerNode, format: format)
                players.append(p)
            }
            let src = bed.node(rate: rate)
            engine.attach(src)
            engine.connect(src, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = muted ? 0 : 1
            try engine.start()
            started = true
        } catch {
            print("Sound unavailable: \(error)")
        }
        return started
    }

    // MARK: Synthesis

    private func render(_ e: Effect) -> AVAudioPCMBuffer {
        var s: [Float]
        switch e {
        case .key:     s = tone(0.035, { _ in 1250 }, wave: .square, amp: 0.12, decay: 90) + noise(0.01, amp: 0.05)
        case .tap:     s = tone(0.05, { _ in 1900 }, amp: 0.22, decay: 70)
        case .toggle:  s = tone(0.03, { _ in 2400 }, amp: 0.15, decay: 120) + silence(0.035) + tone(0.03, { _ in 1700 }, amp: 0.15, decay: 120)
        case .page:    s = mix(noise(0.16, amp: 0.10, decay: 22), tone(0.16, { t in 420 + 900 * t / 0.16 }, amp: 0.04, decay: 20))
        case .open:    s = mix(tone(0.18, { t in 320 + 2600 * t }, amp: 0.18, decay: 14), noise(0.18, amp: 0.04, decay: 18))
        case .close:   s = tone(0.14, { t in 900 - 2800 * t }, amp: 0.16, decay: 18)
        case .strike:  s = mix(tone(0.5, { _ in 98 }, wave: .square, amp: 0.20, decay: 4), tone(0.5, { _ in 104 }, wave: .square, amp: 0.20, decay: 4))
                       s = s.enumerated().map { i, v in v * (0.6 + 0.4 * Float(sin(Double(i) / rate * 2 * .pi * 18))) }   // tremolo buzz
        case .seal:    s = chord([880, 1108.7, 1318.5], step: 0.07, note: 0.5, amp: 0.16)
        case .win:     s = chord([523.3, 659.3, 784, 1046.5, 1318.5], step: 0.12, note: 0.9, amp: 0.15)
        case .lose:    s = mix(tone(1.3, { t in 70 - 40 * t }, amp: 0.5, decay: 2.5), noise(1.3, amp: 0.25, decay: 3))
        case .alarm:   s = tone(0.08, { _ in 1046 }, wave: .square, amp: 0.10, decay: 6) + silence(0.07) + tone(0.08, { _ in 1046 }, wave: .square, amp: 0.10, decay: 6)
        }
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count))!
        buf.frameLength = AVAudioFrameCount(s.count)
        for (i, v) in s.enumerated() { buf.floatChannelData![0][i] = v }
        return buf
    }

    private enum Wave { case sine, square }

    /// Oscillator with a frequency curve over time and an exponential decay, plus a 3 ms attack to avoid clicks.
    private func tone(_ dur: Double, _ freq: (Double) -> Double, wave: Wave = .sine, amp: Float, decay: Double) -> [Float] {
        let n = Int(dur * rate)
        var phase = 0.0
        return (0..<n).map { i in
            let t = Double(i) / rate
            phase += 2 * .pi * max(freq(t), 1) / rate
            let raw = wave == .sine ? sin(phase) : (sin(phase) >= 0 ? 0.7 : -0.7)
            let env = min(1, t / 0.003) * exp(-decay * t)
            return Float(raw * env) * amp
        }
    }

    private func noise(_ dur: Double, amp: Float, decay: Double = 200) -> [Float] {
        var rng = SeededRNG(state: 99)
        return (0..<Int(dur * rate)).map { i in
            Float.random(in: -1...1, using: &rng) * amp * Float(exp(-decay * Double(i) / rate))
        }
    }

    private func silence(_ dur: Double) -> [Float] { Array(repeating: 0, count: Int(dur * rate)) }

    private func mix(_ a: [Float], _ b: [Float]) -> [Float] {
        (0..<max(a.count, b.count)).map { (a[safe: $0] ?? 0) + (b[safe: $0] ?? 0) }
    }

    /// Bell-like arpeggio: each note a sine plus a quiet octave partial.
    private func chord(_ notes: [Double], step: Double, note: Double, amp: Float) -> [Float] {
        var out: [Float] = []
        for (k, f) in notes.enumerated() {
            let n = mix(tone(note, { _ in f }, amp: amp, decay: 5), tone(note, { _ in f * 2 }, amp: amp * 0.25, decay: 9))
            let at = Int(Double(k) * step * rate)
            if out.count < at + n.count { out += Array(repeating: 0, count: at + n.count - out.count) }
            for i in n.indices { out[at + i] += n[i] }
        }
        return out
    }
}

/// Continuous ambience generator running on the audio thread. Targets are written from the main
/// thread and glided toward per sample, so changes never click.
private final class Bed {
    private let lock = NSLock()
    private var target = (hum: 0.0, pitch: 1.0, crackle: 0.0)

    func set(hum: Double, pitch: Double, crackle: Double) {
        lock.lock(); target = (hum, pitch, crackle); lock.unlock()
    }

    func node(rate: Double) -> AVAudioSourceNode {
        var hum = 0.0, pitch = 1.0, crackle = 0.0
        var p1 = 0.0, p2 = 0.0, p3 = 0.0, lfo = 0.0, rumble = 0.0, pop = 0.0
        var rng = SeededRNG(state: 7)
        return AVAudioSourceNode { [weak self] _, _, frames, abl -> OSStatus in
            guard let self else { return noErr }
            self.lock.lock(); let tg = self.target; self.lock.unlock()
            let out = UnsafeMutableAudioBufferListPointer(abl)[0].mData!.assumingMemoryBound(to: Float.self)
            for i in 0..<Int(frames) {
                hum += (tg.hum - hum) * 0.0004
                pitch += (tg.pitch - pitch) * 0.0004
                crackle += (tg.crackle - crackle) * 0.001
                // Drive hum: two detuned low partials and a fifth, breathing slowly, over filtered rumble
                p1 += 2 * .pi * 55 * pitch / rate
                p2 += 2 * .pi * 55.6 * pitch / rate
                p3 += 2 * .pi * 82.5 * pitch / rate
                lfo += 2 * .pi * 0.25 / rate
                rumble += (Double.random(in: -1...1, using: &rng) - rumble) * 0.02
                let drive = (sin(p1) + sin(p2) + 0.5 * sin(p3)) * (0.8 + 0.2 * sin(lfo)) * 0.06 + rumble * 0.5
                // Static: sparse decaying pops, denser as the signal degrades
                if Double.random(in: 0...1, using: &rng) < crackle * 0.0025 { pop = Double.random(in: 0.3...1, using: &rng) }
                pop *= 0.992
                let hiss = Double.random(in: -1...1, using: &rng)
                let stat = hiss * (pop * 0.35 + crackle * 0.012)
                out[i] = Float(drive * hum + stat)
            }
            if p1 > 1e6 { p1 = 0; p2 = 0; p3 = 0 }
            return noErr
        }
    }
}
