// Hearing test screen, ported from FlyEQ (https://github.com/janhurn9400/FlyEQ),
// FlyEQ/Sources/HearingTest/HearingTestView.swift, GPL-3.0. Rebuilt with this app's design system; the flow
// (intro → tones → result) and the result's notes follow the original.
import SwiftUI

/// Pushed from the EQ editor. The test itself is created here (it needs the backend from the environment) and
/// owned by the screen for as long as it is on the stack.
struct HearingTestScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.dismiss) private var dismiss
    let adjust: Bool

    @State private var test: HearingTest?

    var body: some View {
        Group {
            if let test {
                HearingTestFlow(test: test, onClose: { dismiss() })
            } else {
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task { if test == nil { test = HearingTest(backend: backend, adjust: adjust) } }
        // Swiping back mid-test must not leave the flat curve playing or the stream open.
        .onDisappear { test?.abandon() }
    }
}

private struct HearingTestFlow: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore
    @ObservedObject var test: HearingTest
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            switch test.phase {
            case .intro: intro
            case .running: running
            case .result: result
            }
        }
        .animation(.smooth, value: test.phase)
        .animation(.smooth, value: test.hold)
    }

    // MARK: Intro

    private var intro: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "ear.badge.waveform")
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(AppColor.accent)
                Text(language.t("An EQ for your ears"))
                    .font(.system(size: 22, weight: .bold))
                Text(language.t("Studio plays quiet tones at eight pitches on each ear, then boosts the pitches you hear less well — on top of every EQ you choose."))
                    .font(.system(size: 15))
                    .foregroundStyle(AppColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                bullet("speaker.slash", HearingTestModeStore.usesOffMode
                       ? language.t("Find a quiet place. Off mode is on during the test; your own EQ is paused.")
                       : language.t("Find a quiet place. Noise cancellation is on during the test; your own EQ is paused."))
                bullet("earbuds", language.t("Push the earbuds in so they seal well — a loose fit loses the low pitches."))
                bullet("hand.tap", language.t("Tap as soon as you hear a tone, even a faint one. Sometimes nothing plays: don't tap then."))
                bullet("clock", language.t("About five minutes: right ear first, then left."))
                bullet("cross.case", language.t("Not a medical test: it compares how well you hear different pitches, not how well you hear overall."))
                TimelineView(.periodic(from: .now, by: 0.3)) { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        checks
                        Button {
                            test.start()
                        } label: {
                            Label(language.t("Start"), systemImage: "play.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!canStart)
                    }
                }
                .padding(.top, 6)
            }
            .padding(20)
        }
    }

    private var canStart: Bool {
        backend.snapshot?.connected == true
            && backend.snapshot?.chipset == "yfy"
            && SystemVolume.isBluetoothOutput
            && SystemVolume.isOnTarget
    }

    @ViewBuilder private var checks: some View {
        if backend.snapshot?.connected != true {
            status(false, language.t("Connect the earbuds first."))
        } else if backend.snapshot?.chipset != "yfy" {
            status(false, language.t("Personal Tuning needs a TigerBuilder / Airoha (YFY) connection."))
        }
        status(SystemVolume.isBluetoothOutput, SystemVolume.isBluetoothOutput
               ? language.t("Sound goes to the earbuds")
               : language.t("Choose the earbuds as the audio output"))
        if SystemVolume.isOnTarget {
            status(true, language.t("Volume at 50 %"))
        } else {
            let percent = Int(((SystemVolume.current ?? 0) * 100).rounded())
            status(false, language.format("Set the volume to 50 %% with the buttons (now %d%%)", percent))
        }
    }

    private func status(_ ok: Bool, _ text: String) -> some View {
        Label {
            Text(text).font(.system(size: 14))
        } icon: {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? AppColor.good : AppColor.warn)
                .contentTransition(.symbolEffect(.replace))
        }
        .animation(.smooth, value: ok)
    }

    private func bullet(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.system(size: 14))
                .foregroundStyle(AppColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            // One width for every symbol, so all texts start in one line.
            Image(systemName: symbol).foregroundStyle(AppColor.accent).frame(width: 28)
        }
    }

    // MARK: Running

    private var running: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(language.t(test.ear.titleKey))
                            .font(.system(size: 20, weight: .bold))
                        Spacer()
                        Text(language.format("Item %d of %d", test.done, HearingTest.total))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(AppColor.secondaryText)
                            .monospacedDigit()
                    }
                    ProgressView(value: test.progress)
                        .tint(AppColor.accent)
                }
                if let step = test.preparing {
                    preparingCard(step)
                } else if test.hold == .none {
                    hearButton
                    Text(test.falseTap
                         ? language.t("No tone was playing. Tap only when you hear one.")
                         : language.t("Tap when you hear a tone, however quiet."))
                        .font(.system(size: 15))
                        .foregroundStyle(test.falseTap ? AppColor.warn : AppColor.secondaryText)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                    Button {
                        test.pause()
                    } label: {
                        Label(language.t("Pause"), systemImage: "pause.fill")
                            .font(.system(size: 15))
                    }
                    .buttonStyle(.bordered)
                } else {
                    holdCard
                }
            }
            .padding(20)
        }
    }

    private var hearButton: some View {
        Button {
            test.heard()
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "ear")
                    .font(.system(size: 44, weight: .semibold))
                Text(language.t("I hear it"))
                    .font(.system(size: 20, weight: .bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 150)
            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: test.done)
        .accessibilityLabel(language.t("I hear it"))
        .accessibilityHint(language.t("Tap as soon as you hear the tone"))
    }

    /// The first seconds: what is being set up, so it does not look stuck.
    private func preparingCard(_ step: HearingTest.Prep) -> some View {
        let text: String = switch step {
        case .audio: language.t("Starting the sound …")
        case .tuning: language.t("Setting a flat EQ …")
        case .noise: HearingTestModeStore.usesOffMode
            ? language.t("Turning on Off mode …")
            : language.t("Turning on noise cancellation …")
        case .volume: language.t("Checking the volume …")
        }
        return VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text(language.t("Getting ready"))
                .font(.system(size: 17, weight: .bold))
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(AppColor.secondaryText)
                .contentTransition(.opacity)
            Text(language.t("This takes a few seconds. The first tone follows by itself."))
                .font(.system(size: 12))
                .foregroundStyle(AppColor.secondaryText)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
        .animation(.smooth, value: step)
    }

    private var holdCard: some View {
        let content = holdContent
        return VStack(alignment: .leading, spacing: 10) {
            Label(content.title, systemImage: content.symbol)
                .font(.system(size: 17, weight: .bold))
            Text(content.detail)
                .font(.system(size: 15))
                .foregroundStyle(AppColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if content.showsAction {
                Button(content.action) { test.resume() }
                    .font(.system(size: 16, weight: .semibold))
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(AppColor.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var holdContent: (symbol: String, title: String, detail: String, action: String, showsAction: Bool) {
        switch test.hold {
        case .ear:
            ("ear", language.t("Now the left ear"),
             language.t("Same as before, the tones now play on the left."), language.t("Continue"), true)
        case .volume:
            // iOS cannot set the volume: the user does it, and the test resumes by itself.
            ("speaker.wave.2", language.t("The volume changed"),
             language.t("Set it back to 50 % with the buttons; the test continues by itself."), "", false)
        case .noise:
            HearingTestModeStore.usesOffMode
            ? ("person.and.background.striped.horizontal", language.t("Off mode is not active"),
               language.t("The test needs Off mode to stay consistent. Switch it on here or on the earbuds; the test continues by itself."),
               language.t("Turn On Off Mode"), true)
            : ("person.and.background.striped.horizontal", language.t("Noise cancellation is off"),
               language.t("Quiet tones drown in the surroundings without it. Turn it on here or on the earbuds; the test continues by itself."),
               language.t("Turn On Noise Cancellation"), true)
        case .output:
            ("headphones", language.t("The sound is not going to the earbuds"),
             language.t("Choose the earbuds as the audio output again."), language.t("Continue"), true)
        default:
            ("pause.circle", language.t("Paused"),
             language.t("Continue when it is quiet around you."), language.t("Continue"), true)
        }
    }

    // MARK: Result

    private var result: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(language.t("Your personal tuning"))
                    .font(.system(size: 22, weight: .bold))
                Text(language.t(test.gains.allSatisfy { $0 == 0 }
                     ? "You hear all pitches about equally well, so there is little to adjust. Raise the strength to hear a difference."
                     : "Boosts the pitches you heard less well through these earbuds, on top of the EQ that plays. Listen while you move the slider."))
                    .font(.system(size: 15))
                    .foregroundStyle(AppColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                let boosted = test.gains.filter { $0 > 0 }
                if let top = boosted.max() {
                    Text(language.format("%d bands boosted, up to +%d dB", boosted.count, Int(top.rounded())))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppColor.accent)
                        .monospacedDigit()
                }
                GainBars(gains: test.gains)
                    .frame(height: 170)
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .background(AppColor.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .opacity(test.enabled ? 1 : 0.4)
                Toggle(isOn: Binding(get: { test.enabled }, set: { test.enabled = $0 })) {
                    Text(language.t("On (switch off to compare)"))
                        .font(.system(size: 15, weight: .semibold))
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(language.t("Strength"))
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                        Text(language.format("Strength %d%%", Int((test.strength * 100).rounded())))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(AppColor.secondaryText)
                    }
                    Slider(value: Binding(get: { test.strength }, set: { test.strength = $0 }),
                           in: 0...1, step: 0.1)
                        .sensoryFeedback(.selection, trigger: Int((test.strength * 10).rounded()))
                    Text(language.t("20 % is the starting point: a fixed EQ also lifts loud sounds, so it compensates less than a hearing aid."))
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.secondaryText)
                }
                .disabled(!test.enabled)
                if let b = test.result?.balanceHint { balance(b) }
                if let missing = test.result?.notHeard, !missing.isEmpty {
                    note("exclamationmark.triangle",
                         language.format("Not heard even at the loudest tone: %@. The boost there is at most 6 dB. If this surprises you, have your hearing checked.",
                                         missing.map(Self.hz).joined(separator: ", ")))
                }
                if let low = test.result?.lowLoss {
                    note("waveform.path",
                         language.format("The low pitches (250–500 Hz) came out about %d dB weaker. With earbuds that is usually the fit or noise under the seal, not your hearing, so the boost there stays at most 3 dB. A deeper fit or other ear tips can help.",
                                         Int(low.rounded())))
                }
                if test.result?.inconsistent == true {
                    note("exclamationmark.triangle",
                         language.t("Some answers did not fit together (the repeated 1 kHz tone, or taps while nothing played). The result may be inaccurate: retake the test in a quiet place."))
                }
                note("info.circle",
                     language.t("Plays on top of every EQ while Studio is connected. Saved flash slots and shared preset codes keep the plain curve — the tuning is never baked into them."))
                if test.isNew {
                    HStack(spacing: 10) {
                        Button(language.t("Discard")) {
                            test.cancel()
                            onClose()
                        }
                        .buttonStyle(.bordered)
                        Button {
                            test.keep()
                            onClose()
                        } label: {
                            Label(language.t("Keep"), systemImage: "checkmark")
                                .font(.system(size: 16, weight: .semibold))
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    HStack(spacing: 10) {
                        Button(language.t("Remove"), role: .destructive) {
                            test.remove()
                            onClose()
                        }
                        .buttonStyle(.bordered)
                        Button(language.t("Retake Test")) { test.retake() }
                            .buttonStyle(.bordered)
                        Spacer(minLength: 0)
                        Button(language.t("Done")) { onClose() }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(20)
        }
    }

    private func balance(_ b: Double) -> some View {
        let db = Int(abs(b).rounded())
        return note("dial.medium", b > 0
            ? language.format("Your left ear needs about %d dB more. Your tuning is the same for both ears, so move the balance a little to the left (Settings › Accessibility › Audio & Visual › Balance).", db)
            : language.format("Your right ear needs about %d dB more. Your tuning is the same for both ears, so move the balance a little to the right (Settings › Accessibility › Audio & Visual › Balance).", db))
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(.system(size: 12))
                .foregroundStyle(AppColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(AppColor.secondaryText)
        }
    }

    private static func hz(_ f: Double) -> String {
        f >= 1000 ? (f / 1000 == (f / 1000).rounded() ? "\(Int(f / 1000)) kHz" : "\(f / 1000) kHz") : "\(Int(f)) Hz"
    }
}

/// The ten band offsets as bars (0 to +`HearingProfile.maxBoost` dB).
private struct GainBars: View {
    let gains: [Double]

    var body: some View {
        HStack(alignment: .bottom, spacing: 7) {
            ForEach(gains.indices, id: \.self) { index in
                let boost = gains[index]
                VStack(spacing: 4) {
                    Text(boost > 0 ? String(format: "+%.0f", boost) : " ")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(AppColor.accent)
                    Capsule()
                        .fill(boost == 0 ? AppColor.capsule : AppColor.accent)
                        .frame(height: max(2, boost / HearingProfile.maxBoost * 110))
                    Text(Self.label(HearingProfile.bandFrequencies[index]))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AppColor.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(boost > 0
                    ? "\(Self.label(HearingProfile.bandFrequencies[index])): plus \(Int(boost.rounded())) decibels"
                    : "\(Self.label(HearingProfile.bandFrequencies[index])): no boost")
            }
        }
    }

    static func label(_ frequency: Double) -> String {
        frequency >= 1000 ? "\(Int(frequency / 1000))k" : "\(Int(frequency))"
    }
}
