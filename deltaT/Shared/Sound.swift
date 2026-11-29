import AVFoundation
import Foundation

/// Sound for both phones, synthesised at launch: no audio files to license or bundle.
/// Protected against iOS audio route changes, interruptions, and 60 Hz main-thread retry stalls.
final class Sound {
    static let shared = Sound()

    enum Effect: CaseIterable {
        case key, tap, toggle, open, close, strike, seal, win, lose, alarm, page
    }

    static func play(_ e: Effect) { shared.play(e) }

    var muted: Bool {
        didSet {
            UserDefaults.standard.set(muted, forKey: "soundMuted")
            if graphBuilt {
                engine.mainMixerNode.outputVolume = muted ? 0 : 1
            }
        }
    }

    private var engine = AVAudioEngine()
    private let rate = 44_100.0
    private lazy var format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [Effect: AVAudioPCMBuffer] = [:]
    private let bed = Bed()
    private var graphBuilt = false
    private var sessionConfigured = false
    private var lastStartFailureUptime: TimeInterval = -100

    private init() {
        muted = UserDefaults.standard.bool(forKey: "soundMuted")
        for e in Effect.allCases { buffers[e] = render(e) }
        observeAudioNotifications()
    }

    /// Pre-warms the audio engine after launch so the first button tap on the lobby never blocks UI.
    func prewarm() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            _ = self?.start()
        }
    }

    private func observeAudioNotifications() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            // Hardware route/sample-rate changed; rebuild cleanly on next sound instead of crashing
            self.rebuildGraphOnNextStart()
        }
        #if os(iOS)
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            let typeVal = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if typeVal == AVAudioSession.InterruptionType.began.rawValue {
                self.bed.set(hum: 0, pitch: 1)
            } else if typeVal == AVAudioSession.InterruptionType.ended.rawValue {
                self.sessionConfigured = false
                self.lastStartFailureUptime = -100
            }
        }
        #endif
    }

    private func rebuildGraphOnNextStart() {
        if engine.isRunning { engine.stop() }
        players.removeAll()
        engine = AVAudioEngine()
        graphBuilt = false
        sessionConfigured = false
    }

    // MARK: Public

    func play(_ e: Effect) {
        guard !muted, let buf = buffers[e], start(), engine.isRunning, !players.isEmpty else { return }
        let p = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        guard p.engine != nil, engine.isRunning else { return }
        p.stop()
        p.scheduleBuffer(buf, at: nil, options: [])
        if engine.isRunning {
            p.play()
        }
    }

    /// Ambience targets, called from the game clock. `hum` 0...1 drive level, `pitch` ≥ 1.
    func ambience(hum: Double, pitch: Double) {
        let safeHum = hum.isFinite ? max(0, min(1.5, hum)) : 0
        let safePitch = pitch.isFinite ? max(0.5, min(4.0, pitch)) : 1
        guard safeHum > 0 ? start() : engine.isRunning else { return }
        bed.set(hum: safeHum, pitch: safePitch)
    }

    // MARK: Engine

    @discardableResult private func start() -> Bool {
        if engine.isRunning { return true }

        // Never hammer AVAudioSession at 60 Hz from Mission.tick() if audio is temporarily unavailable!
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastStartFailureUptime >= 2.0 else { return false }

        do {
            #if os(iOS)
            if !sessionConfigured {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                try session.setActive(true)
                sessionConfigured = true
            }
            #endif

            if !graphBuilt {
                players.removeAll()
                for _ in 0..<8 {
                    let p = AVAudioPlayerNode()
                    engine.attach(p)
                    engine.connect(p, to: engine.mainMixerNode, format: format)
                    players.append(p)
                }
                let src = bed.node(format: format)
                engine.attach(src)
                engine.connect(src, to: engine.mainMixerNode, format: format)
                graphBuilt = true
            }
            engine.mainMixerNode.outputVolume = muted ? 0 : 1
            engine.prepare()
            try engine.start()
        } catch {
            lastStartFailureUptime = now
            sessionConfigured = false
        }
        return engine.isRunning
    }

    // MARK: Synthesis

    private func render(_ e: Effect) -> AVAudioPCMBuffer {
        var s: [Float]
        switch e {
        case .key:     s = tone(0.035, { _ in 1250 }, wave: .square, amp: 0.32, decay: 90) + noise(0.01, amp: 0.14)
        case .tap:     s = tone(0.05, { _ in 1900 }, amp: 0.45, decay: 70)
        case .toggle:  s = tone(0.03, { _ in 2400 }, amp: 0.36, decay: 120) + silence(0.035) + tone(0.03, { _ in 1700 }, amp: 0.36, decay: 120)
        case .page:    s = mix(noise(0.16, amp: 0.25, decay: 22), tone(0.16, { t in 420 + 900 * t / 0.16 }, amp: 0.12, decay: 20))
        case .open:    s = mix(tone(0.18, { t in 320 + 2600 * t }, amp: 0.38, decay: 14), noise(0.18, amp: 0.10, decay: 18))
        case .close:   s = tone(0.14, { t in 900 - 2800 * t }, amp: 0.36, decay: 18)
        case .strike:  s = mix(tone(0.5, { _ in 98 }, wave: .square, amp: 0.38, decay: 4), tone(0.5, { _ in 104 }, wave: .square, amp: 0.38, decay: 4))
                       s = s.enumerated().map { i, v in v * (0.6 + 0.4 * Float(sin(Double(i) / rate * 2 * .pi * 18))) }
        case .seal:    s = chord([880, 1108.7, 1318.5], step: 0.07, note: 0.5, amp: 0.36)
        case .win:     s = chord([523.3, 659.3, 784, 1046.5, 1318.5], step: 0.12, note: 0.9, amp: 0.36)
        case .lose:    s = mix(tone(1.3, { t in 70 - 40 * t }, amp: 0.60, decay: 2.5), noise(1.3, amp: 0.30, decay: 3))
        case .alarm:   s = tone(0.08, { _ in 1046 }, wave: .square, amp: 0.30, decay: 6) + silence(0.07) + tone(0.08, { _ in 1046 }, wave: .square, amp: 0.30, decay: 6)
        }
        let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count))!
        buf.frameLength = AVAudioFrameCount(s.count)
        for (i, v) in s.enumerated() { buf.floatChannelData![0][i] = v }
        return buf
    }

    private enum Wave { case sine, square }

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

private final class Bed {
    private let lock = NSLock()
    private var target = (hum: 0.0, pitch: 1.0)

    func set(hum: Double, pitch: Double) {
        lock.lock(); target = (hum, pitch); lock.unlock()
    }

    func node(format: AVAudioFormat) -> AVAudioSourceNode {
        let rate = format.sampleRate
        var hum = 0.0, pitch = 1.0
        var p1 = 0.0, p2 = 0.0, p3 = 0.0, lfo = 0.0, rumble = 0.0
        var rng = SeededRNG(state: 7)
        return AVAudioSourceNode(format: format) { [weak self] _, _, frames, abl -> OSStatus in
            guard let self else { return noErr }
            self.lock.lock(); let tg = self.target; self.lock.unlock()
            let buffers = UnsafeMutableAudioBufferListPointer(abl)
            for i in 0..<Int(frames) {
                hum += (tg.hum - hum) * 0.0004
                pitch += (tg.pitch - pitch) * 0.0004
                p1 += 2 * .pi * 55 * pitch / rate
                p2 += 2 * .pi * 55.6 * pitch / rate
                p3 += 2 * .pi * 82.5 * pitch / rate
                lfo += 2 * .pi * 0.25 / rate
                rumble += (Double.random(in: -1...1, using: &rng) - rumble) * 0.02
                let drive = (sin(p1) + sin(p2) + 0.5 * sin(p3)) * (0.8 + 0.2 * sin(lfo)) * 0.14 + rumble * 0.7
                let rawSample = Float(drive * hum)
                let sample = rawSample.isFinite ? rawSample : 0
                for buf in buffers {
                    buf.mData?.assumingMemoryBound(to: Float.self)[i] = sample
                }
            }
            if p1 > 1e6 { p1 = 0; p2 = 0; p3 = 0; lfo = 0 }
            return noErr
        }
    }
}
