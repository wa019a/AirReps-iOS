// Hearing test runner and tone playback, ported from FlyEQ
// (https://github.com/janhurn9400/FlyEQ), FlyEQ/Sources/HearingTest/HearingTest.swift and HearingAudio.swift,
// GPL-3.0. Adapted to this app's backend: the flat test curve and the noise-control switch go through the
// Studio bridge, and the system volume is read-only on iOS, so the user sets it and the test waits while it
// drifts (FlyEQ sets it itself on the Mac).
import AVFoundation
import Foundation

/// Which ear a tone plays on; the test runs the right ear first.
enum HearingEar: Int, CaseIterable {
    case right, left

    var titleKey: String {
        switch self {
        case .right: "Right ear"
        case .left: "Left ear"
        }
    }
}

/// Test tones: three short pulses of a sine on one ear, with soft edges (no clicks). The level is digital
/// (dBFS), the system volume stays fixed during the test.
@MainActor
final class HearingTonePlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var format: AVAudioFormat?

    static let pulse = 0.225, gap = 0.15, ramp = 0.025, pulses = 3

    func start() throws {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try AVAudioSession.sharedInstance().setActive(true)
        guard format == nil else { return }
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        let f = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 48000, channels: 2)!
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: f)
        engine.prepare()
        try engine.start()
        player.play()
        format = f
    }

    func stop() {
        player.stop()
        engine.stop()
        format = nil
        engine.detach(player)
    }

    /// Plays one step and returns when it has been played. `level` nil = silence of the same length.
    func play(frequency: Double, level: Double?, ear: HearingEar) async {
        guard let format, engine.isRunning,
              let buffer = Self.buffer(format: format, frequency: frequency, level: level, ear: ear) else {
            try? await Task.sleep(for: .seconds(Self.duration))
            return
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { _ in c.resume() }
        }
    }

    static var duration: Double { Double(pulses) * pulse + Double(pulses - 1) * gap }

    private static func buffer(format: AVAudioFormat, frequency: Double, level: Double?, ear: HearingEar) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate
        let frames = AVAudioFrameCount(duration * rate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = frames
        for c in 0..<2 { channels[c].update(repeating: 0, count: Int(frames)) }
        guard let level else { return buffer }
        let amplitude = pow(10, level / 20)
        let out = channels[ear == .left ? 0 : 1]
        let period = pulse + gap
        for i in 0..<Int(frames) {
            let t = Double(i) / rate
            let inPulse = t.truncatingRemainder(dividingBy: period)
            guard inPulse < pulse else { continue }
            // Raised-cosine edges.
            let edge = min(inPulse, pulse - inPulse)
            let env = edge < ramp ? 0.5 - 0.5 * cos(Double.pi * edge / ramp) : 1
            out[i] = Float(amplitude * env * sin(2 * Double.pi * frequency * t))
        }
        return buffer
    }
}

/// The system volume and output during the test: the volume must stay at `target`, and the sound must go to the
/// earbuds. iOS only lets apps read the volume, so the user sets it before starting and the test pauses while it
/// is off target.
@MainActor
enum SystemVolume {
    static let target: Float = 0.5
    static let tolerance: Float = 0.04
    static var canSet: Bool { false }

    static var isOnTarget: Bool { current.map { abs($0 - target) <= tolerance } ?? false }

    /// 0…1, nil when unknown.
    static var current: Float? { AVAudioSession.sharedInstance().outputVolume }

    /// The sound goes to Bluetooth headphones.
    static var isBluetoothOutput: Bool {
        let bluetooth: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { bluetooth.contains($0.portType) }
    }
}

/// Runs the hearing test: right ear, then left, eight frequencies each, one `HearingSearch` per frequency. During
/// the test the earbuds play a flat curve (no own EQ, no Personal Tuning) with noise cancellation on; both are
/// restored afterwards. The result is a `TuningProfile` laid over every curve while it is switched on. Also opens
/// on an existing result to adjust it (`adjust: true`).
@MainActor
final class HearingTest: ObservableObject {
    enum Phase: Equatable {
        case intro, running, result
    }

    /// What the test sets up before the first tone (takes a few seconds; shown so it does not look stuck).
    enum Prep: Equatable {
        case audio, tuning, noise, volume
    }

    /// Why the test waits.
    enum Hold: Equatable {
        case none, user, volume, output, ear
        /// Noise cancellation is off (the buds report another mode): quiet tones would drown in the surroundings.
        case noise
    }

    let backend: StudioBackend

    @Published private(set) var phase = Phase.intro
    @Published private(set) var hold = Hold.none
    /// Set while getting ready, nil once the tones start.
    @Published private(set) var preparing: Prep?
    @Published private(set) var ear = HearingEar.right
    @Published private(set) var done = 0
    /// A tap during a silent catch step: shown briefly.
    @Published private(set) var falseTap = false
    /// The result comes from a test just taken (Discard / Keep), not from opening an existing one (Remove / Done).
    @Published private(set) var isNew = false
    /// The profile shown on the result screen and stored when it changes.
    @Published private(set) var result: TuningProfile?

    /// Eight pitches per ear plus the 1 kHz retest.
    static let total = (HearingProfile.frequencies.count + 1) * HearingEar.allCases.count
    /// The 1 kHz retest may differ this much (dB) before the result counts as uncertain.
    static let retestTolerance = 10.0
    /// Taps at silence over the whole test from which the result counts as uncertain.
    static let falseTapLimit = 3
    /// Shortest time after a tone in which a tap still counts for it (s).
    static let responseWindow = 0.8

    private let tone = HearingTonePlayer()
    private var tapped = false
    private var task: Task<Void, Never>?
    private var previousNoise: String?
    /// The profile before this window opened: Discard goes back to it.
    private let previousProfile: TuningProfile?

    init(backend: StudioBackend, adjust: Bool = false) {
        self.backend = backend
        previousProfile = PersonalTuningStore.load(for: backend.tuningKey)
        if adjust, previousProfile != nil {
            result = previousProfile
            phase = .result
        }
    }

    var progress: Double { Double(done) / Double(Self.total) }

    var gains: [Double] { result?.offsets ?? [] }

    var strength: Double {
        get { result?.strength ?? HearingProfile.defaultStrength }
        set {
            result?.strength = newValue
            persistAndApply()
        }
    }

    var enabled: Bool {
        get { result?.enabled ?? false }
        set {
            result?.enabled = newValue
            persistAndApply()
        }
    }

    // MARK: Flow

    func start() {
        guard phase == .intro else { return }
        // A flat curve without Personal Tuning, and quiet surroundings: set up in `prepare()`, one step after
        // the other.
        done = 0
        phase = .running
        task = Task { await run() }
    }

    func heard() {
        guard phase == .running, hold == .none else { return }
        tapped = true
    }

    func pause() { if hold == .none { hold = .user } }

    func resume() {
        if hold == .noise {
            Task { await backend.setAncMode(HearingTestModeStore.mode) }
            return  // continues by itself once the buds report it
        }
        if hold == .user || hold == .ear || (hold == .volume && SystemVolume.isOnTarget)
            || (hold == .output && SystemVolume.isBluetoothOutput) {
            hold = .none
        }
    }

    /// Cancel or Discard: everything as before this window opened.
    func cancel() {
        task?.cancel()
        if phase == .running {
            Task {
                await restoreSurroundings()
                stopToneAfterRestore()
            }
        } else {
            tone.stop()
        }
        if result != previousProfile {
            result = previousProfile
            PersonalTuningStore.save(previousProfile, for: backend.tuningKey)
            Task { await reapply() }
        }
    }

    /// Remove the compensation altogether.
    func remove() {
        result = nil
        PersonalTuningStore.save(nil, for: backend.tuningKey)
        Task { await reapply() }
    }

    /// Keep the result and close: the surroundings are already restored, nothing left to undo.
    func keep() {
        guard phase == .result else { return }
        tone.stop()
    }

    /// The screen went away without a button (swipe back). Stop the tones and restore what played before; a
    /// finished result stays stored (the user saw it), a running test leaves the previous profile in place.
    func abandon() {
        guard phase != .intro else { return }
        task?.cancel()
        Task {
            await restoreSurroundings()
            stopToneAfterRestore()
        }
        if phase == .running, result != previousProfile {
            result = previousProfile
            PersonalTuningStore.save(previousProfile, for: backend.tuningKey)
            Task { await reapply() }
        }
    }

    /// Take the test again (from an existing result).
    func retake() {
        isNew = false
        phase = .intro
    }

    private func persistAndApply() {
        guard let result else { return }
        PersonalTuningStore.save(result, for: backend.tuningKey)
        Task { await reapply() }
    }

    /// The stored curve without the tuning, or with it when a profile is switched on.
    private func reapply() async {
        let profile = PersonalTuningStore.load(for: backend.tuningKey)
        let base = currentBase
        guard base.count == HearingProfile.bandFrequencies.count else { return }
        let curve = profile?.enabled == true ? profile?.applied(to: base) ?? base : base
        await backend.setEqPreview(curve)
    }

    /// The curve the buds restore with: the bridge's stored EQ (the test's live previews never touch it).
    private var currentBase: [Double] {
        backend.snapshot?.eqEditor?.bands.map(\.gain) ?? []
    }

    private func restoreSurroundings() async {
        // The EQ command goes first; noise control after it so the two do not overlap.
        await reapply()
        if let previousNoise, previousNoise != backend.snapshot?.anc?.mode {
            try? await Task.sleep(for: .milliseconds(600))
            await backend.setAncMode(previousNoise)
        }
        previousNoise = nil
    }

    /// Closes the audio stream only once the EQ is back, so the restore lands while the stream still runs.
    private func stopToneAfterRestore() {
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            await waitForCommands()
            try? await Task.sleep(for: .seconds(1))
            tone.stop()
        }
    }

    /// Waits until no EQ or noise control command is on its way (at most 10 s).
    private func waitForCommands() async {
        for _ in 0..<100 where backend.snapshot?.pending["eqLive"] == true
            || backend.snapshot?.pending["ancMode"] == true {
            try? await Task.sleep(for: .milliseconds(100))
            if Task.isCancelled { return }
        }
    }

    // MARK: Test loop

    /// One change at a time, with the audio stream already running. The earbuds' sound processor runs only while
    /// audio streams to them (live EQ commands are refused otherwise). So: open the stream (silence) first, let it
    /// settle, then lay the flat curve on live, then noise control.
    private func prepare() async {
        defer { preparing = nil }
        preparing = .audio
        do { try tone.start() } catch { backend.lastError = error.localizedDescription }
        try? await Task.sleep(for: .seconds(1.5))
        if Task.isCancelled { return }
        preparing = .tuning
        // Flat, sent live only: the stored curve keeps, and it goes out without the tuning.
        await backend.setEqPreview([Double](repeating: 0, count: HearingProfile.bandFrequencies.count))
        await waitForCommands()
        if noiseModeMismatch {
            preparing = .noise
            try? await Task.sleep(for: .milliseconds(400))
            previousNoise = backend.snapshot?.anc?.mode
            await backend.setAncMode(HearingTestModeStore.mode)
            await waitForCommands()
        }
        try? await Task.sleep(for: .milliseconds(400))
        if Task.isCancelled { return }
        preparing = .volume
        // iOS cannot set the volume; the intro asks for 50 % and the test waits while it drifts.
        try? await Task.sleep(for: .seconds(1))
    }

    /// One pitch on one ear: a coarse and a fine run (a third when they disagree). Nil when cancelled.
    private func measure(_ index: Int, ear e: HearingEar, estimate: Double?) async -> HearingSearch? {
        var search = HearingSearch(catchTrial: Bool.random(), startLevel: HearingSearch.startLevel(estimate: estimate),
                                   orient: estimate == nil)
        while let step = search.current {
            await waitWhileHeld()
            if Task.isCancelled { return nil }
            tapped = false
            await tone.play(frequency: HearingProfile.frequencies[index], level: step.level, ear: e)
            // Time to react, the Bluetooth delay included, and a pause of random length so the next tone is not
            // predictable. A tap anywhere in it belongs to this tone: near the threshold people often notice only
            // the last pulse, and a late tap must not count for the next, louder step.
            try? await Task.sleep(for: .seconds(Self.responseWindow + Double.random(in: 0...0.4)))
            if Task.isCancelled { return nil }
            if hold != .none { continue }  // paused meanwhile: play this step again
            if tapped {
                if step.level == nil { flashFalseTap() }
                search.tap()
            } else {
                search.timeout()
            }
        }
        return search
    }

    private func run() async {
        await prepare()
        let notHeardLevel = HearingSearch.ceiling + HearingSearch.step
        var thresholds: [HearingEar: [Double]] = [:]
        var notHeard: [Double] = []
        var inconsistent = false
        var falseTaps = 0
        for e in HearingEar.allCases {
            ear = e
            if e == .left {
                hold = .ear  // short pause with "now the left ear"
                await waitWhileHeld()
            }
            var measured = [Double?](repeating: nil, count: HearingProfile.frequencies.count)
            for index in HearingProfile.order {
                // Start a little below what is expected (the other ear at this pitch, else the nearest pitch
                // measured); without any estimate a coarse orientation run comes first.
                let estimate = thresholds[.right]?[index] ?? HearingProfile.nearestMeasured(index, in: measured)
                guard let search = await measure(index, ear: e, estimate: estimate) else { return }
                measured[index] = search.threshold ?? notHeardLevel
                falseTaps += search.falseTaps
                if search.notHeard, !notHeard.contains(HearingProfile.frequencies[index]) {
                    notHeard.append(HearingProfile.frequencies[index])
                }
                done += 1
            }
            var values = measured.map { $0 ?? notHeardLevel }
            // Reliability: 1 kHz once more, now with practice. The two results are averaged; far apart, the
            // result says so.
            let k = HearingProfile.order[0]
            guard let again = await measure(k, ear: e, estimate: values[k]) else { return }
            let second = again.threshold ?? notHeardLevel
            falseTaps += again.falseTaps
            if abs(second - values[k]) > Self.retestTolerance { inconsistent = true }
            values[k] = (values[k] + second) / 2
            done += 1
            thresholds[e] = values
        }
        if falseTaps >= Self.falseTapLimit { inconsistent = true }
        await finish(TuningProfile(left: thresholds[.left] ?? [], right: thresholds[.right] ?? [],
                                   notHeard: notHeard,
                                   strength: previousProfile?.strength ?? HearingProfile.defaultStrength,
                                   inconsistent: inconsistent ? true : nil))
    }

    /// The test is over: the user's own EQ plays again, now with the new tuning on top.
    private func finish(_ profile: TuningProfile) async {
        PersonalTuningStore.save(profile, for: backend.tuningKey)
        result = profile  // still suspended: nothing is sent yet
        await restoreSurroundings()
        stopToneAfterRestore()
        isNew = true
        phase = .result
    }

    /// Waits while paused; also pauses by itself when the volume or the output changes.
    private func waitWhileHeld() async {
        while !Task.isCancelled {
            if hold == .none {
                if !SystemVolume.isBluetoothOutput { hold = .output }
                else if !SystemVolume.isOnTarget { hold = .volume }
                else if noiseModeMismatch { hold = .noise }
                else { return }
            }
            try? await Task.sleep(for: .milliseconds(250))
            if hold == .noise, !noiseModeMismatch { hold = .none }
            if hold == .volume, SystemVolume.isOnTarget, !SystemVolume.canSet { hold = .none }
            if hold == .output, SystemVolume.isBluetoothOutput { hold = .none }
        }
    }

    /// The buds report a mode other than the one chosen for this test (nil = unknown, then the test does not wait).
    private var noiseModeMismatch: Bool {
        guard let anc = backend.snapshot?.anc, anc.supported, let mode = anc.mode else { return false }
        return mode != HearingTestModeStore.mode
    }

    private func flashFalseTap() {
        falseTap = true
        Task { try? await Task.sleep(for: .seconds(2.5)); falseTap = false }
    }
}
