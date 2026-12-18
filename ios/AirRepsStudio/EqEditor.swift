import SwiftUI
import UIKit

/// The web EQ tab's parametric editor: curve, 10 faders, curated presets,
/// flash slots and share codes. YFY (Airoha) connections only.
struct EqEditorScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore
    let initial: NativeSnapshot.NativeEqEditor
    let currentPending: Bool

    @State private var gains: [Double]
    @State private var curveName: String
    @State private var importPresented = false
    @State private var importText = ""
    @State private var importError: String?
    @State private var savedFlash = false
    @State private var copiedFlash = false
    @State private var useOffForTest = HearingTestModeStore.usesOffMode
    /// The stored Personal Tuning result, if one exists. Refreshed on return from the hearing test.
    @State private var tuning: TuningProfile?

    init(editor: NativeSnapshot.NativeEqEditor, pending: Bool) {
        initial = editor
        currentPending = pending
        _gains = State(initialValue: editor.bands.map(\.gain))
        _curveName = State(initialValue: editor.name)
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Text(curveName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    EqCurveView(gains: gains)
                        .frame(height: 120)
                    faderRow
                    Text(language.t("32 Hz → 16 kHz · ±12 dB · applied live while you drag"))
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.secondaryText)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section(language.t("Presets")) {
                ForEach(initial.presets) { preset in
                    PresetRow(preset: preset,
                              selected: matches(preset.gains),
                              onSelect: {
                                  gains = preset.gains
                                  sendBands(preset.gains)
                              })
                }
            }

            personalTuningSection

            Section {
                Button {
                    Task {
                        if let code = await backend.exportEqShareCode() {
                            UIPasteboard.general.string = code
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            withAnimation(.smooth) { copiedFlash = true }
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            withAnimation(.smooth) { copiedFlash = false }
                        } else {
                            UINotificationFeedbackGenerator().notificationOccurred(.error)
                        }
                    }
                } label: {
                    Label(copiedFlash ? language.t("Copied") : language.t("Copy share code"),
                          systemImage: copiedFlash ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 16))
                        .frame(maxWidth: .infinity)
                        .contentTransition(.opacity)
                }
                .buttonStyle(PressFeedbackButtonStyle())
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))

                Button {
                    importText = ""
                    importError = nil
                    importPresented = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                } label: {
                    Label(language.t("Import code…"), systemImage: "square.and.arrow.down")
                        .font(.system(size: 16))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PressFeedbackButtonStyle())
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }

            Section {
                Picker(language.t("Slot"), selection: $slot) {
                    ForEach(1...4, id: \.self) { Text(language.format("Slot %d", $0)).tag($0) }
                }
                .pickerStyle(.segmented)

                Button {
                    Task {
                        let ok = await backend.saveEqSlot(slot)
                        UINotificationFeedbackGenerator().notificationOccurred(ok ? .success : .error)
                        guard ok else { return }
                        withAnimation(.smooth) { savedFlash = true }
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        withAnimation(.smooth) { savedFlash = false }
                    }
                } label: {
                    HStack {
                        Spacer()
                        if currentPending {
                            ProgressView().controlSize(.small)
                        }
                        Text(savedFlash ? language.t("Saved to buds") : language.t("Save to buds"))
                            .font(.system(size: 16, weight: .semibold))
                            .contentTransition(.opacity)
                        Spacer()
                    }
                    .frame(height: 34)
                }
                .buttonStyle(PressFeedbackButtonStyle())
                .foregroundStyle(.tint)
                .disabled(currentPending)
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))

                Text(language.format("Writes the curve to flash NVKEY slot %d on both buds and activates it — it survives reboots.", slot))
                    .font(.system(size: 12))
                    .foregroundStyle(AppColor.secondaryText)
            } header: {
                Text(language.t("Save to buds"))
            } footer: {
                EmptyView()
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black.ignoresSafeArea())
        .contentMargins(.bottom, 96, for: .scrollContent)
        .navigationTitle(language.t("Equalizer"))
        .navigationBarTitleDisplayMode(.inline)
        // Returning from the hearing test: pick up the stored result.
        .onAppear { tuning = PersonalTuningStore.load(for: backend.tuningKey) }
        .alert(language.t("Import EQ code"), isPresented: $importPresented) {
            TextField("AIRREPS-EQ1:…", text: $importText)
            Button(language.t("Import")) {
                Task {
                    if let name = await backend.importEqShareCode(importText) {
                        curveName = name
                        // The refreshed bands arrive with the next snapshot.
                    } else if let error = backend.lastError {
                        importError = error
                    }
                }
            }
            Button(language.t("Cancel"), role: .cancel) {}
        } message: {
            Text(importError ?? language.t("Paste an AIRREPS-EQ1: code or AutoEQ / EqualizerAPO filters."))
        }
        // An import replaces both name and curve in the store.
        .onChange(of: initial.name) { _, newName in
            curveName = newName
            gains = initial.bands.map(\.gain)
        }
    }

    @State private var slot = 1

    /// Personal Tuning: a hearing test's result laid over this curve while it plays. It is not part of the
    /// curve itself — the faders, flash slots and share codes all stay plain.
    @ViewBuilder private var personalTuningSection: some View {
        Section {
            if let profile = tuning {
                Toggle(isOn: Binding(
                    get: { tuning?.enabled ?? false },
                    set: { setTuningEnabled($0) }
                )) {
                    Label(language.t("Personal Tuning"), systemImage: "ear.badge.waveform")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(language.t("Strength"))
                            .font(.system(size: 15))
                        Spacer()
                        Text(language.format("Strength %d%%", Int((profile.strength * 100).rounded())))
                            .font(.system(size: 15))
                            .monospacedDigit()
                            .foregroundStyle(AppColor.secondaryText)
                    }
                    Slider(value: Binding(
                        get: { tuning?.strength ?? HearingProfile.defaultStrength },
                        set: { setTuningStrength($0) }
                    ), in: 0...1, step: 0.1) { editing in
                        // One command per drag, not per tick: the slider commits when the finger lifts.
                        if !editing { applyTuning() }
                    }
                    Text(language.t("Boosts the pitches the test found you hear less well, on top of this curve."))
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.secondaryText)
                }
                .disabled(!profile.enabled)

                Toggle(isOn: Binding(
                    get: { useOffForTest },
                    set: { newValue in
                        useOffForTest = newValue
                        HearingTestModeStore.usesOffMode = newValue
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(language.t("Use Off mode during hearing test"))
                            .font(.system(size: 15))
                        Text(language.t("Instead of Noise Cancellation"))
                            .font(.system(size: 12))
                            .foregroundStyle(AppColor.secondaryText)
                    }
                }

                NavigationLink {
                    HearingTestScreen(adjust: true)
                } label: {
                    Label(language.t("Retake Test …"), systemImage: "ear")
                        .font(.system(size: 16))
                }
            } else {
                NavigationLink {
                    HearingTestScreen(adjust: false)
                } label: {
                    Label(language.t("Hearing Test …"), systemImage: "ear")
                        .font(.system(size: 16))
                }
                Text(language.t("A short test finds the pitches you hear less well and boosts them on top of this EQ."))
                    .font(.system(size: 12))
                    .foregroundStyle(AppColor.secondaryText)

                Toggle(isOn: Binding(
                    get: { useOffForTest },
                    set: { newValue in
                        useOffForTest = newValue
                        HearingTestModeStore.usesOffMode = newValue
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(language.t("Use Off mode during hearing test"))
                            .font(.system(size: 15))
                        Text(language.t("Instead of Noise Cancellation"))
                            .font(.system(size: 12))
                            .foregroundStyle(AppColor.secondaryText)
                    }
                }
            }
        } header: {
            Text(language.t("Personal Tuning"))
        }
    }

    /// Sends the base curve, then the tuning on top of it when one is switched on. The stored curve and the
    /// share codes only ever see the base; the layer plays live and is re-sent on reconnect.
    private func sendBands(_ base: [Double]) {
        Task {
            await backend.setEqBands(base)
            if tuning?.enabled == true, let tuned = tuning?.applied(to: base) {
                await backend.setEqPreview(tuned)
            }
        }
    }

    /// The audible effect of a toggle or strength change, without touching the stored curve.
    private func applyTuning() {
        Task {
            if let tuning, tuning.enabled {
                await backend.setEqPreview(tuning.applied(to: gains))
            } else {
                await backend.setEqPreview(gains)
            }
        }
    }

    private func setTuningEnabled(_ on: Bool) {
        guard var profile = tuning else { return }
        profile.enabled = on
        tuning = profile
        PersonalTuningStore.save(profile, for: backend.tuningKey)
        applyTuning()
    }

    private func setTuningStrength(_ value: Double) {
        guard var profile = tuning else { return }
        profile.strength = value
        tuning = profile
        PersonalTuningStore.save(profile, for: backend.tuningKey)
    }

    /// All bands fit the width at once: each column takes an equal share, no scrolling.
    private var faderRow: some View {
        HStack(spacing: 0) {
            ForEach(initial.bands.indices, id: \.self) { index in
                FaderColumn(
                    frequency: initial.bands[index].freq,
                    gain: Binding(
                        get: { gains[index] },
                        set: { gains[index] = $0 }
                    ),
                    onCommit: { sendBands(gains) }
                )
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 62)
    }

    private func matches(_ presetGains: [Double]) -> Bool {
        guard presetGains.count == gains.count else { return false }
        return zip(presetGains, gains).allSatisfy { abs($0 - $1) < 0.05 }
    }
}

/// Visible press state plus a restrained scale: plain `.plain` buttons look dead on iOS.
private struct PressFeedbackButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                (configuration.isPressed ? AppColor.accent.opacity(0.16) : Color.clear),
                in: Rectangle()
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// One curated-preset row: checkmark, name, short description.
private struct PresetRow: View {
    let preset: NativeSnapshot.NativeEqEditor.Preset
    let selected: Bool
    let onSelect: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onSelect()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .frame(width: 16)
                    .opacity(selected ? 1 : 0)
                Text(preset.name)
                    .font(.system(size: 16, weight: selected ? .semibold : .regular))
                    .foregroundStyle(.white)
                Spacer()
                Text(preset.description)
                    .font(.system(size: 11))
                    .foregroundStyle(AppColor.secondaryText)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressFeedbackButtonStyle())
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }
}

/// One rotated ±12 dB fader with its frequency label.
private struct FaderColumn: View {
    let frequency: Double
    @Binding var gain: Double
    let onCommit: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Slider(value: $gain, in: -12...12) { editing in
                if !editing { onCommit() }
            }
            .rotationEffect(.degrees(-90))
            .frame(width: 132, height: 30)
            .frame(width: 30, height: 132)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(AppColor.secondaryText)
        }
        .padding(.vertical, 2)
    }

    private var label: String {
        frequency >= 1000 ? "\(Int(frequency / 1000))k" : "\(Int(frequency))"
    }
}

/// Straight-line response curve over a log frequency axis, like the web's MiniCurve.
private struct EqCurveView: View {
    let gains: [Double]

    private static let frequencies: [Double] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: height / 2))
                    path.addLine(to: CGPoint(x: width, y: height / 2))
                }
                .stroke(Color.white.opacity(0.12), lineWidth: 1)

                Path { path in
                    for (index, gain) in gains.enumerated() where index < Self.frequencies.count {
                        let x = Self.xPosition(Self.frequencies[index], width: width)
                        let y = (1 - (gain + 12) / 24) * height
                        if index == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(AppColor.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private static func xPosition(_ hertz: Double, width: CGFloat) -> CGFloat {
        let normalized = log2(hertz / 20) / log2(20000 / 20)
        return CGFloat(normalized) * width
    }
}
