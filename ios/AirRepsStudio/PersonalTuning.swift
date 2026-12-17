// Personal Tuning: hearing test → EQ layer.
// Ported from FlyEQ (https://github.com/janhurn9400/FlyEQ), RaceKit/Sources/RaceKit/HearingProfile.swift,
// GPL-3.0. The math and the threshold search follow the original; the peaking-EQ response is written here
// because the iOS app has no RaceKit.
import AVFoundation
import Foundation

enum PersonalTuning {
    /// Test frequencies in Hz (audiometric, 250 Hz–8 kHz).
    static let frequencies: [Double] = [250, 500, 1000, 2000, 3000, 4000, 6000, 8000]
    /// Order the test plays them in: 1 kHz first.
    static let order: [Int] = [2, 3, 4, 5, 6, 7, 1, 0]
    /// Normal hearing threshold in dB SPL at `frequencies` (estimate for earbuds, see FlyEQ's notes).
    static let reference: [Double] = [14.45, 6.95, 3.95, 5.1, 3.6, 4.8, 10.15, 14.05]
    /// The ten graphic EQ bands the result is built from.
    static let bandFrequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static let bandQ = 1.4
    static let sampleRate = 48000.0
    /// Most boost per band.
    static let maxBoost = 6.0
    /// Most boost at the low pitches (250 and 500 Hz bands).
    static let lowBoostLimit = 3.0
    /// Loss in dB that counts as normal and is not compensated.
    static let normalRange = 5.0
    /// Default share of the remaining loss that is compensated.
    static let defaultStrength = 0.2
    static let referenceRange = 2..<8

    /// Loss per test frequency relative to the best-hearing frequencies (0 = as good as the best).
    static func relativeLoss(_ thresholds: [Double]) -> [Double] {
        let rel = zip(thresholds, reference).map { $0 - $1 }
        let best = referenceRange.map { rel[$0] }.sorted().prefix(2)
        let floor = best.reduce(0, +) / Double(best.count)
        return rel.map { max(0, $0 - floor) }
    }

    /// Loss of both ears per test frequency (mean of left and right): the buds play one curve for both ears.
    static func combinedLoss(left: [Double], right: [Double]) -> [Double] {
        zip(relativeLoss(left), relativeLoss(right)).map { ($0 + $1) / 2 }
    }

    /// The measured threshold of the test frequency nearest to `index` (in octaves), as a starting point.
    static func nearestMeasured(_ index: Int, in values: [Double?]) -> Double? {
        let candidates = values.indices.filter { values[$0] != nil && $0 != index }
        guard let best = candidates.min(by: {
            abs(log2(frequencies[$0] / frequencies[index])) < abs(log2(frequencies[$1] / frequencies[index]))
        }) else { return nil }
        return values[best]
    }

    /// Target boost per band: the loss beyond `normalRange` within the band's octave, times `strength`.
    static func target(loss: [Double], strength: Double) -> [Double] {
        let s = min(max(strength, 0), 1)
        func octave(_ f: Double) -> Double {
            let lo = f / 2.0.squareRoot()
            let hi = f * 2.0.squareRoot()
            let inside = frequencies.indices.filter { frequencies[$0] >= lo && frequencies[$0] < hi }
            let sum = inside.map { max(0, loss[$0] - normalRange) }.reduce(0, +)
            return sum / Double(max(inside.count, 1))
        }
        return bandFrequencies.map { f in
            let value: Double
            if f < 250 {
                value = octave(250)
            } else if f == 16000 {
                value = octave(8000) / 2
            } else {
                value = octave(f)
            }
            return min(value * s, f <= 500 ? lowBoostLimit : maxBoost)
        }
    }

    /// Whole-dB gains for the ten bands whose summed response matches `target`.
    static func gains(target: [Double]) -> [Double] {
        var g = target
        for _ in 0..<12 {
            let now = responseDB(gains: g, at: bandFrequencies)
            var next = g
            for i in g.indices {
                next[i] = min(max(g[i] + 0.7 * (target[i] - now[i]), -maxBoost), maxBoost)
            }
            g = next
        }
        return g.map { min(max($0.rounded(), 0), maxBoost) }
    }

    /// The whole chain: thresholds of both ears (dBFS) → ten band offsets in dB.
    static func offsets(left: [Double], right: [Double], strength: Double = defaultStrength) -> [Double] {
        gains(target: target(loss: combinedLoss(left: left, right: right), strength: strength))
    }

    /// Adds the stored Personal Tuning offsets to a set of EQ gains, when it is switched on.
    static func applied(to base: [Double]) -> [Double] {
        guard let profile = PersonalTuningStore.load(), profile.enabled,
              profile.left.count == frequencies.count, profile.right.count == frequencies.count,
              base.count == bandFrequencies.count else { return base }
        let extra = offsets(left: profile.left, right: profile.right, strength: profile.strength)
        return zip(base, extra).map { min(max($0 + $1, -12), 12) }
    }

    // MARK: Peaking-EQ response (RBJ cookbook biquads, cascaded)

    static func responseDB(gains: [Double], at freqs: [Double]) -> [Double] {
        freqs.map { f in
            var total = 0.0
            for (i, g) in gains.enumerated() {
                total += peakingDB(f0: bandFrequencies[i], gain: g, q: bandQ, f: f)
            }
            return total
        }
    }

    private static func peakingDB(f0: Double, gain: Double, q: Double, f: Double) -> Double {
        let a = pow(10, gain / 40)
        let w0 = 2 * Double.pi * f0 / sampleRate
        let alpha = sin(w0) / (2 * q)
        let b0 = 1 + alpha * a
        let b1 = -2 * cos(w0)
        let b2 = 1 - alpha * a
        let a0 = 1 + alpha / a
        let a1 = -2 * cos(w0)
        let a2 = 1 - alpha / a
        let w = 2 * Double.pi * f / sampleRate
        func magnitude(_ c0: Double, _ c1: Double, _ c2: Double) -> Double {
            let re = c0 + c1 * cos(w) + c2 * cos(2 * w)
            let im = -(c1 * sin(w) + c2 * sin(2 * w))
            return (re * re + im * im).squareRoot()
        }
        return 20 * log10(magnitude(b0, b1, b2) / magnitude(a0, a1, a2))
    }

    // MARK: Test tone (16-bit stereo WAV, one channel at a time)

    /// A tone at `dbFS` on one ear (channel 0 = left, 1 = right), with 50 ms fades.
    static func toneWAV(frequency: Double, dbFS: Double, channel: Int, seconds: Double = 1.5) -> Data {
        let rate = Int(sampleRate)
        let amplitude = pow(10, dbFS / 20)
        let frames = Int(seconds * sampleRate)
        let fade = Int(0.05 * sampleRate)
        var pcm = Data()
        for n in 0..<frames {
            var envelope = 1.0
            if n < fade { envelope = Double(n) / Double(fade) }
            if n > frames - fade { envelope = min(envelope, Double(frames - n) / Double(fade)) }
            let s = amplitude * envelope * sin(2 * Double.pi * frequency * Double(n) / sampleRate)
            let sample = Int16(max(-1, min(1, s)) * 32767)
            for c in 0..<2 {
                pcm.append(littleEndian(c == channel ? sample : 0))
            }
        }
        var wav = Data()
        wav.append(Data("RIFF".utf8))
        wav.append(littleEndian(UInt32(36 + pcm.count)))
        wav.append(Data("WAVE".utf8))
        wav.append(Data("fmt ".utf8))
        wav.append(littleEndian(UInt32(16)))
        wav.append(littleEndian(UInt16(1)))
        wav.append(littleEndian(UInt16(2)))
        wav.append(littleEndian(UInt32(rate)))
        wav.append(littleEndian(UInt32(rate * 4)))
        wav.append(littleEndian(UInt16(4)))
        wav.append(littleEndian(UInt16(16)))
        wav.append(Data("data".utf8))
        wav.append(littleEndian(UInt32(pcm.count)))
        wav.append(pcm)
        return wav
    }

    private static func littleEndian<T: FixedWidthInteger>(_ value: T) -> Data {
        withUnsafeBytes(of: value.littleEndian) { Data($0) }
    }
}

/// One Personal Tuning result: thresholds in dBFS per test frequency, for each ear.
struct TuningProfile: Codable, Equatable {
    var left: [Double]
    var right: [Double]
    var strength: Double
    var enabled: Bool
}

enum PersonalTuningStore {
    private static let key = "personalTuning.profile"

    static func load() -> TuningProfile? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(TuningProfile.self, from: data)
    }

    static func save(_ profile: TuningProfile?) {
        if let profile, let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

/// One threshold search, ascending method: every run starts below the threshold and gets louder until the user
/// taps. A coarse run in 5 dB steps finds the region, a fine run in 2.5 dB steps measures it again. Two runs that
/// agree are averaged; otherwise a third fine run decides (median of three). Ported from FlyEQ's HearingSearch.
struct HearingSearch {
    enum Run { case orient, coarse, fine }
    enum Step { case tone(Double), silent, done }

    static let start = -90.0
    static let step = 5.0
    static let fineStep = 2.5
    /// Loudest test tone. Beyond it the frequency counts as not heard.
    static let ceiling = -20.0
    static let orientStep = 10.0
    static let belowEstimate = 10.0
    static let fineBelow = 7.5
    static let agreement = 7.5
    static let restartBelow = 10.0

    private(set) var runs: [Double] = []
    private(set) var falseTaps = 0
    private var finished = false
    private var level: Double
    private var run: Run
    private var firstTone = true
    private var silentLeft = 0
    private var catchPending: Bool

    /// `catchTrial`: one step of the coarse run is silent. `orient`: begin with an uncounted run in 10 dB steps.
    init(catchTrial: Bool, startLevel: Double = HearingSearch.start, orient: Bool = false) {
        catchPending = catchTrial
        run = orient ? .orient : .coarse
        level = min(max(startLevel, HearingSearch.start), HearingSearch.ceiling)
    }

    /// Start level for a frequency whose nearest measured threshold is `estimate` (nil = unknown).
    static func startLevel(estimate: Double?) -> Double {
        guard let estimate else { return start }
        return min(max(estimate - belowEstimate, start), ceiling)
    }

    var current: Step {
        if finished { return .done }
        return silentLeft > 0 ? .silent : .tone(level)
    }

    /// Threshold in dBFS once the search is done.
    var threshold: Double? {
        guard finished else { return nil }
        if runs.count == 3 { return runs.sorted()[1] }
        return runs.reduce(0, +) / Double(runs.count)
    }

    private var stepSize: Double {
        switch run {
        case .orient: return HearingSearch.orientStep
        case .coarse: return HearingSearch.step
        case .fine: return HearingSearch.fineStep
        }
    }

    private mutating func restart(at newLevel: Double) {
        level = max(HearingSearch.start, newLevel)
        firstTone = true
        silentLeft = 0
    }

    /// The user tapped "I heard it" during the current step.
    mutating func tap() {
        switch current {
        case .done:
            return
        case .silent:
            falseTaps += 1
            restart(at: level - HearingSearch.restartBelow)
        case .tone:
            if firstTone && level > HearingSearch.start {
                restart(at: level - HearingSearch.restartBelow)
                return
            }
            switch run {
            case .orient:
                run = .coarse
                restart(at: level - 15)
            case .coarse:
                runs.append(result(level))
                run = .fine
                restart(at: level - HearingSearch.fineBelow)
            case .fine:
                endFineRun(result(level))
            }
        }
    }

    /// The current step ended without a tap.
    mutating func timeout() {
        switch current {
        case .done:
            return
        case .silent:
            silentLeft -= 1
        case .tone:
            firstTone = false
            level += stepSize
            if level > HearingSearch.ceiling {
                if run == .fine {
                    endFineRun(HearingSearch.ceiling + HearingSearch.step)
                } else {
                    runs = [HearingSearch.ceiling + HearingSearch.step]
                    finished = true
                }
                return
            }
            if run == .coarse && catchPending {
                catchPending = false
                silentLeft = 1
            }
        }
    }

    private mutating func endFineRun(_ value: Double) {
        runs.append(value)
        if runs.count == 3 || abs(runs[0] - runs[1]) <= HearingSearch.agreement {
            finished = true
        } else {
            restart(at: min(runs[0], runs[1]) - HearingSearch.fineBelow)
        }
    }

    /// The threshold lies between the level heard and the step before.
    private func result(_ heard: Double) -> Double {
        heard <= HearingSearch.start ? heard : heard - stepSize / 2
    }
}
