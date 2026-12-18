// Personal Tuning: hearing test → EQ layer, laid on top of whatever curve plays.
//
// HearingProfile and HearingSearch are ported from FlyEQ
// (https://github.com/janhurn9400/FlyEQ), RaceKit/Sources/RaceKit/HearingProfile.swift, GPL-3.0. Both are
// checked against FlyEQ's own vectors (shared/fixtures/hearing-profile.json): all 8 EQ cases and all 6
// searches reproduce exactly. The peaking-EQ response below mirrors RaceKit's AirohaPEQ.responseDB for
// peaking bands (the only kind this port builds); the two agree to ~1e-14 dB over random 10-band curves.
//
// The earbuds are not calibrated, so the test cannot measure absolute hearing levels. It measures the quietest
// level heard per frequency (in dBFS, at a fixed system volume) and compares the *shape* with normal hearing:
// frequencies heard worse than the others get boosted. Not a medical test.
import Foundation

enum HearingProfile {
    /// Test frequencies in Hz (audiometric, 250 Hz–8 kHz).
    static let frequencies: [Double] = [250, 500, 1000, 2000, 3000, 4000, 6000, 8000]
    /// Order the test plays them in: 1 kHz first (easy to hear, gets the user used to the task).
    static let order: [Int] = [2, 3, 4, 5, 6, 7, 1, 0]
    /// Normal hearing threshold in dB SPL at `frequencies`: the mean of the free-field curve (ISO 389-7: open ear,
    /// with the ear canal's 3–4 kHz resonance) and the insert-earphone curve (ISO 389-2 in an occluded-ear simulator,
    /// IEC 60318-4, as listed for ER-3A / IP30: deep foam tip, no resonance). Earbuds sit in between: they seal the
    /// canal, but shallower than a foam tip. No standard covers them, so this is an estimate. The free-field curve
    /// alone boosted treble for normal ears, the insert curve alone took all of it away.
    static let reference: [Double] = [14.45, 6.95, 3.95, 5.1, 3.6, 4.8, 10.15, 14.05]

    /// The ten graphic EQ bands the result is built from (same as the app's 10-band EQ).
    static let bandFrequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandQ = 1.4
    /// Most boost per band. Static EQ applies at every level, so loud passages get it too; hearing aid fittings
    /// give little gain for mild losses, and the one earbud app found to compute its compensation as a static EQ
    /// (SoundPeats adaptive EQ, read 2026-12-07) stops at +6 dB.
    static let maxBoost = 6.0
    /// Most boost at the low pitches (250 and 500 Hz bands). In-ear thresholds there mostly measure the seal and
    /// masking (body noise under a sealed tip, noise-cancelling hiss), not hearing.
    static let lowBoostLimit = 3.0
    /// Combined loss at 250/500 Hz from which the result mentions the limit (heard clearly worse there).
    static let lowLossNote = 10.0
    /// Loss in dB that counts as normal and is not compensated: the step size of the test and the scatter between
    /// two runs are of that order. Without it measurement noise only ever turns into boost.
    static let normalRange = 5.0
    /// Default share of the remaining loss that is compensated. Well below the half-gain rule of hearing aids: the
    /// EQ is static (no compression), so it also lifts loud sounds. About what SoundPeats' static adaptive EQ gives
    /// (+6 dB for a threshold 35 dB above its normal).
    static let defaultStrength = 0.2

    /// Loss per test frequency in dB relative to the best-hearing frequencies (0 = as good as the best), from the
    /// thresholds of one ear in dBFS. Normalised by the mean of the two best frequencies from 1 kHz up, so one lucky
    /// tap does not shift everything. The low pitches do not set the reference: in-ear thresholds there depend on
    /// the seal and the earbuds' bass, and a good value there would raise every other band (a bass cut in effect).
    static func relativeLoss(_ thresholds: [Double]) -> [Double] {
        precondition(thresholds.count == frequencies.count)
        let rel = zip(thresholds, reference).map { $0 - $1 }
        let best = rel[referenceRange].sorted().prefix(2)
        let floor = best.reduce(0, +) / Double(best.count)
        return rel.map { max(0, $0 - floor) }
    }

    /// Test frequencies that set the reference level (1–8 kHz).
    static let referenceRange = 2..<8

    /// The measured threshold of the test frequency closest to `index` (in octaves), as a starting point for the
    /// search there; nil when nothing is measured yet.
    static func nearestMeasured(_ index: Int, in values: [Double?]) -> Double? {
        values.indices.filter { values[$0] != nil && $0 != index }
            .min { abs(log2(frequencies[$0] / frequencies[index])) < abs(log2(frequencies[$1] / frequencies[index])) }
            .flatMap { values[$0] }
    }

    /// Loss of both ears per test frequency (mean of left and right): the buds play one curve for both ears.
    static func combinedLoss(left: [Double], right: [Double]) -> [Double] {
        zip(relativeLoss(left), relativeLoss(right)).map { ($0 + $1) / 2 }
    }

    /// The low pitches (250 and 500 Hz) were heard clearly worse than the best ones: the largest combined loss
    /// there in dB, or nil below `lowLossNote`. The boost there stays limited; this is only for the result note.
    static func lowLoss(left: [Double], right: [Double]) -> Double? {
        let loss = combinedLoss(left: left, right: right)
        let worst = max(loss[0], loss[1])
        return worst >= lowLossNote ? worst : nil
    }

    /// How much more the left ear needs than the right, in dB (mean over 500 Hz–4 kHz; negative = right needs
    /// more). Measured with the raw thresholds, so an ear that is quieter overall shows up here.
    static func balance(left: [Double], right: [Double]) -> Double {
        let mid = 1...5
        let diff = mid.map { left[$0] - right[$0] }
        return diff.reduce(0, +) / Double(diff.count)
    }

    /// Target boost at each of the ten bands: the loss beyond `normalRange` within the band's octave times `strength`; below 250 Hz (not
    /// tested) the 250 Hz value carries on, so the bass is not cut once the level is matched; at most
    /// `lowBoostLimit` up to 500 Hz (the seal of the earbud dominates there), half of 8 kHz at 16 kHz (not tested).
    static func target(loss: [Double], strength: Double) -> [Double] {
        precondition(loss.count == frequencies.count)
        let s = min(max(strength, 0), 1)
        func octave(_ f: Double) -> Double {
            let inside = frequencies.indices.filter { frequencies[$0] >= f / 2.squareRoot() && frequencies[$0] < f * 2.squareRoot() }
            return inside.map { max(0, loss[$0] - normalRange) }.reduce(0, +) / Double(max(inside.count, 1))
        }
        return bandFrequencies.map { f in
            let value: Double
            switch f {
            case ..<250: value = octave(250)
            case 16000: value = octave(8000) / 2
            default: value = octave(f)
            }
            return min(value * s, f <= 500 ? lowBoostLimit : maxBoost)
        }
    }

    /// Whole-dB gains for the ten bands whose summed response matches `target` (neighbouring octave bands overlap,
    /// so copying the target would overshoot).
    static func gains(target: [Double]) -> [Double] {
        var g = target
        for _ in 0..<12 {
            let now = responseDB(gains: g, at: bandFrequencies)
            g = zip(g, zip(target, now)).map { min(max($0 + 0.7 * ($1.0 - $1.1), -maxBoost), maxBoost) }
        }
        return g.map { min(max($0.rounded(), 0), maxBoost) }
    }

    /// The whole chain: thresholds of both ears (dBFS) → ten band gains.
    static func gains(left: [Double], right: [Double], strength: Double = defaultStrength) -> [Double] {
        gains(target: target(loss: combinedLoss(left: left, right: right), strength: strength))
    }

    // MARK: Peaking-EQ response

    /// Ideal summed response in dB of ten peaking bands (frequency, gain, Q from `bandFrequencies`/`bandQ`) at the
    /// given frequencies. RBJ cookbook biquads like RaceKit's `AirohaPEQ.responseDB`; for peaking bands the two
    /// agree to ~1e-14 dB (the iOS app has no RaceKit, so the biquads live here).
    static func responseDB(gains: [Double], at frequencies: [Double], sampleRate fs: Double = 48000) -> [Double] {
        let coefficients = zip(bandFrequencies, gains).map { biquad(frequency: $0, gain: $1, q: bandQ, fs: fs) }
        return frequencies.map { f in
            let w = 2 * Double.pi * f / fs
            let (cw, sw, c2w, s2w) = (cos(w), sin(w), cos(2 * w), sin(2 * w))
            return coefficients.reduce(0) { sum, c in
                let (b0, b1, b2, a0, a1, a2) = c
                let nr = b0 + b1 * cw + b2 * c2w, ni = -(b1 * sw + b2 * s2w)
                let dr = a0 + a1 * cw + a2 * c2w, di = -(a1 * sw + a2 * s2w)
                return sum + 10 * log10((nr * nr + ni * ni) / (dr * dr + di * di))
            }
        }
    }

    /// RBJ Audio EQ Cookbook peaking biquad (b0, b1, b2, a0, a1, a2), unnormalised.
    private static func biquad(frequency: Double, gain: Double, q: Double, fs: Double) -> (Double, Double, Double, Double, Double, Double) {
        let a = pow(10, gain / 40)
        let w0 = 2 * Double.pi * frequency / fs
        let alpha = sin(w0) / (2 * q), c = cos(w0)
        return (1 + alpha * a, -2 * c, 1 - alpha * a, 1 + alpha / a, -2 * c, 1 - alpha / a)
    }
}

/// One threshold search, ascending method as in audiometry: every run starts below the threshold and gets louder
/// until the user taps. A coarse run in 5 dB steps finds the region, a fine run in 2.5 dB steps from 7.5 dB below
/// it measures it again. Each run counts the middle between the level heard and the step before (the threshold
/// lies in between). Two runs that agree within `agreement` are averaged; otherwise a third fine run decides
/// (median of three).
///
/// Rules that keep a run honest:
/// - A tap at the first tone of a run does not count (the run did not start below the threshold): it starts again
///   10 dB lower.
/// - With `catchTrial`, one step of the coarse run is silent; a tap there counts as a false tap and restarts the run
///   10 dB lower.
/// - Without an estimate an uncounted orientation run in 10 dB steps comes first; the coarse run starts 15 dB below
///   its tap.
/// - A coarse run past `ceiling` ends the search: not heard (threshold `ceiling + step`).
struct HearingSearch: Sendable {
    /// Where a search without an estimate starts (inaudible at the test volume for normal hearing). Also the floor.
    static let start = -90.0
    static let step = 5.0
    static let fineStep = 2.5
    /// Loudest test tone. Beyond it the frequency counts as not heard (threshold `ceiling + step`).
    static let ceiling = -20.0
    /// Step of the orientation run (`orient`): coarse, to find the region fast.
    static let orientStep = 10.0
    /// How far below an estimate (the nearest measured frequency) a search starts: two silent steps.
    static let belowEstimate = 10.0
    /// How far below the coarse result a fine run starts.
    static let fineBelow = 7.5
    /// Two runs further apart than this (dB) need a third.
    static let agreement = 7.5
    /// How much lower a run starts again after a false tap or a tap at its first tone.
    static let restartBelow = 10.0

    struct Step: Equatable, Sendable {
        /// Level in dBFS; nil for a silent catch step.
        let level: Double?
    }

    enum Run: Sendable { case orient, coarse, fine }

    /// The result of each counted run in dBFS.
    private(set) var runs: [Double] = []
    private var finished = false
    private var level: Double
    private var run: Run
    /// The run is at its first tone.
    private var firstTone = true
    private var silentLeft = 0
    /// The silent catch step is still to come.
    private var catchPending: Bool
    private(set) var falseTaps = 0

    /// `catchTrial`: whether one step of the coarse run is silent. `startLevel`: where the search starts.
    /// `orient`: begin with an uncounted run in 10 dB steps (no estimate known yet).
    init(catchTrial: Bool, startLevel: Double = HearingSearch.start, orient: Bool = false) {
        catchPending = catchTrial
        run = orient ? .orient : .coarse
        level = min(max(startLevel, Self.start), Self.ceiling)
    }

    /// Start level for a frequency whose nearest measured threshold is `estimate` (nil = unknown).
    static func startLevel(estimate: Double?) -> Double {
        guard let estimate else { return start }
        return min(max(estimate - belowEstimate, start), ceiling)
    }

    /// The step to play now, or nil when the threshold is known.
    var current: Step? {
        guard !finished else { return nil }
        return silentLeft > 0 ? Step(level: nil) : Step(level: level)
    }

    /// Threshold in dBFS once the search is done: mean of two runs, median of three.
    var threshold: Double? {
        guard finished else { return nil }
        if runs.count == 3 { return runs.sorted()[1] }
        return runs.reduce(0, +) / Double(runs.count)
    }

    /// True when the frequency was not heard even at the loudest level.
    var notHeard: Bool { (threshold ?? -.infinity) > Self.ceiling }

    private var stepSize: Double {
        switch run {
        case .orient: Self.orientStep
        case .coarse: Self.step
        case .fine: Self.fineStep
        }
    }

    private mutating func restart(at newLevel: Double) {
        level = max(Self.start, newLevel)
        firstTone = true
        silentLeft = 0
    }

    /// The user tapped "heard it" during the current step.
    mutating func tap() {
        guard let step = current else { return }
        if step.level == nil {
            // Tapped at silence.
            falseTaps += 1
            restart(at: level - Self.restartBelow)
            return
        }
        if firstTone, level > Self.start {
            // Heard right away: the run did not start below the threshold.
            restart(at: level - Self.restartBelow)
            return
        }
        switch run {
        case .orient:
            run = .coarse
            restart(at: level - 15)
        case .coarse:
            runs.append(result(level))
            run = .fine
            restart(at: level - Self.fineBelow)
        case .fine:
            endFineRun(result(level))
        }
    }

    /// The current step ended without a tap.
    mutating func timeout() {
        guard let step = current else { return }
        if step.level == nil { silentLeft -= 1; return }
        firstTone = false
        level += stepSize
        if level > Self.ceiling {
            if run == .fine {
                // Heard in the coarse run, not in this one up to the loudest tone.
                endFineRun(Self.ceiling + Self.step)
            } else {
                runs = [Self.ceiling + Self.step]
                finished = true
            }
            return
        }
        if run == .coarse, catchPending {
            catchPending = false
            silentLeft = 1
        }
    }

    /// Two runs that agree are enough; otherwise a third one starts below both.
    private mutating func endFineRun(_ value: Double) {
        runs.append(value)
        if runs.count == 3 || abs(runs[0] - runs[1]) <= Self.agreement {
            finished = true
        } else {
            restart(at: min(runs[0], runs[1]) - Self.fineBelow)
        }
    }

    /// A run's result: the threshold lies between the level heard and the step before; at the floor, the floor.
    private func result(_ heard: Double) -> Double {
        heard <= Self.start ? heard : heard - stepSize / 2
    }
}

/// The result of the hearing test: thresholds per test frequency for each ear, laid over whatever curve plays.
/// Personal: never in shared presets, and flash slots are saved without it (it plays live while the app is
/// connected, and is re-sent on reconnect).
struct TuningProfile: Codable, Equatable {
    /// Quietest level heard per test frequency (`HearingProfile.frequencies`), dBFS.
    var left: [Double]
    var right: [Double]
    /// Test frequencies not heard even at the loudest tone.
    var notHeard: [Double] = []
    var strength = HearingProfile.defaultStrength
    var enabled = true
    var date = Date()
    /// The repeated 1 kHz measurement differed by more than 10 dB from the first, or there were too many taps at
    /// silence: the result is uncertain.
    var inconsistent: Bool?

    /// Ten band offsets (0…`HearingProfile.maxBoost` dB) laid over the curve.
    var offsets: [Double] { HearingProfile.gains(left: left, right: right, strength: strength) }

    /// The curve that plays: the offsets laid over `base` by `TuningLayer`, which clamps to the EQ's ±12 dB.
    func applied(to base: [Double]) -> [Double] {
        guard enabled else { return base }
        return TuningLayer.apply(offsets, to: base)
    }

    /// Largest loss at 250/500 Hz when the low pitches were heard clearly worse (their boost stays limited).
    var lowLoss: Double? { HearingProfile.lowLoss(left: left, right: right) }

    /// Left minus right in dB, when the difference is worth a balance hint (3 dB or more).
    var balanceHint: Double? {
        let b = HearingProfile.balance(left: left, right: right)
        return abs(b) >= 3 ? b : nil
    }
}

/// Personal Tuning laid over a 10-band curve: adds the offsets band by band, clamped to the EQ's ±12 dB.
/// Ported from upstream `applyTuningLayer` (src/lib/personalTuning.ts). Bands within 1/3 octave of each other
/// share the offset, so a boost is not added once per overlapping band.
enum TuningLayer {
    static let gainLimit = 12.0
    static let overlapOctaves = 1.0 / 3.0

    static func apply(_ offsets: [Double], to base: [Double], amount: Double = 1) -> [Double] {
        let bands = HearingProfile.bandFrequencies
        guard base.count == bands.count, offsets.count == bands.count else { return base }
        let k = min(max(amount.isFinite ? amount : 0, 0), 1)
        if k == 0 { return base }
        return bands.indices.map { i in
            let sharing = bands.filter { abs(log2($0 / bands[i])) < overlapOctaves }.count
            let add = offsets[i] * k / Double(max(sharing, 1))
            if abs(add) < 0.05 { return base[i] }
            return min(max(base[i] + add, -gainLimit), gainLimit)
        }
    }
}

/// Stored results, one per pair of earbuds: keyed by both bud serials, so each pair keeps its own tuning.
enum PersonalTuningStore {
    private static let prefix = "airreps.tuning.v1."

    /// Storage key from the bud serials; nil when neither bud reports one (nothing is stored then).
    static func deviceKey(serialLeft: String?, serialRight: String?) -> String? {
        let parts = [serialLeft, serialRight].map { ($0 ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.contains(where: { !$0.isEmpty }) else { return nil }
        return parts.joined(separator: "|")
    }

    static func load(for key: String?) -> TuningProfile? {
        guard let key, let data = UserDefaults.standard.data(forKey: prefix + key) else { return nil }
        return try? JSONDecoder().decode(TuningProfile.self, from: data)
    }

    static func save(_ profile: TuningProfile?, for key: String?) {
        guard let key else { return }
        if let profile, let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: prefix + key)
        } else {
            UserDefaults.standard.removeObject(forKey: prefix + key)
        }
    }

    static func isEnabled(for key: String?) -> Bool { load(for: key)?.enabled == true }
}

enum HearingTestModeStore {
    private static let key = "personalTuning.hearingTestNoiseMode"

    /// The noise mode to force while a Personal Tuning hearing test is running. ANC is the default.
    static var usesOffMode: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    static var mode: String { usesOffMode ? "off" : "anc" }
}
