import SwiftUI

// MARK: - Theme
// Mirrors FlyEQ's AirPods-settings look: black canvas, dark capsule groups,
// white primary text and thin battery rings.

enum AppColor {
    /// The icon's palette: teal at the top left, coral at the bottom right. The byte values are sampled
    /// from AirReps.icon so the shell and the icon stay in step.
    private static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(red: red / 255, green: green / 255, blue: blue / 255)
    }

    static let accent = rgb(24, 135, 155)   // #18879B, the icon's teal
    static let good = Color(red: 0.16, green: 0.66, blue: 0.42)
    static let warn = Color(red: 0.93, green: 0.62, blue: 0.13)
    static let low = rgb(248, 74, 50)       // #F84A32, the icon's coral

    static let card = Color(white: 0.115)
    static let capsule = Color(white: 0.17)
    static let secondaryText = Color(white: 0.62)
    static let headingText = Color(white: 0.57)

    static func battery(_ percent: Int) -> Color {
        percent <= 15 ? low : percent <= 30 ? warn : good
    }
}

// MARK: - Root

struct NativeRootView: View {
    @StateObject private var backend = StudioBackend()
    @StateObject private var language = LanguageStore()
    @State private var modelsOpen = false

    var body: some View {
        // iOS 26's UIKit-backed TabView does not propagate environment objects written outside
        // it into tab content, so every tab (and the sheet/overlay closures) injects explicitly.
        TabView {
            StudioScreen(modelsOpen: $modelsOpen)
                .environmentObject(backend)
                .environmentObject(language)
                .tabItem { Label(language.t("Controls"), systemImage: "slider.horizontal.3") }
            EqTab()
                .environmentObject(backend)
                .environmentObject(language)
                .tabItem { Label(language.t("EQ"), systemImage: "slider.vertical.3") }
            IdentityScreen()
                .environmentObject(backend)
                .environmentObject(language)
                .tabItem { Label(language.t("Identity"), systemImage: "touchid") }
            LabScreen()
                .environmentObject(backend)
                .environmentObject(language)
                .tabItem { Label(language.t("Advanced"), systemImage: "flask") }
        }
        .environmentObject(backend)
        .environmentObject(language)
        .sheet(isPresented: $modelsOpen) {
            ModelsSheet(currentModel: backend.snapshot?.modelName)
                .environmentObject(backend)
                .environmentObject(language)
        }
        .overlay(alignment: .bottom) {
            ToastOverlay()
                .environmentObject(backend)
                .environmentObject(language)
                .padding(.bottom, 54)
        }
        .preferredColorScheme(.dark)
        .tint(AppColor.accent)
        .onChange(of: language.language) { _, _ in backend.syncLocale() }
    }
}

// MARK: - Studio tab

private struct StudioScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @Binding var modelsOpen: Bool

    var body: some View {
        Group {
            if backend.snapshot?.connected == true, let snapshot = backend.snapshot {
                DeviceScreen(snapshot: snapshot, modelsOpen: $modelsOpen)
            } else if backend.isReady {
                ConnectScreen()
            } else {
                LaunchScreen()
            }
        }
    }
}

/// Shown until the web backend posts its first snapshot.
private struct LaunchScreen: View {
    @EnvironmentObject private var language: LanguageStore

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "airpods.pro")
                .font(.system(size: 40, weight: .medium))
                .foregroundStyle(AppColor.accent)
                .symbolEffect(.pulse)
            Text(language.t("Starting Studio…"))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(AppColor.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { AuraBackground().ignoresSafeArea() }
    }
}

// MARK: - Connect

private struct ConnectScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                LanguageMenu()
                    .padding(.trailing, 20)
                    .padding(.top, 8)
            }
            Spacer()
            AppMark()
            VStack(spacing: 6) {
                Text(language.t("AirReps Studio"))
                    .font(.system(size: 28, weight: .bold))
                Text(language.t("Tune your earbuds over Bluetooth LE: battery, noise control, EQ presets and live packet logs."))
                    .font(.system(size: 15))
                    .foregroundStyle(AppColor.secondaryText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 36)
            }
            .padding(.top, 18)

            if backend.snapshot?.connecting != nil {
                StatusHeader()
                    .padding(.top, 30)
            }
            Spacer()

            VStack(alignment: .leading, spacing: 10) {
                point("lock.shield", language.t("Only read and settings commands are sent — firmware and flash memory stay untouched."))
                point("antenna.radiowaves.left.and.right", language.t("Your earbuds stay connected for audio; Studio uses an extra control channel."))
            }
            .padding(.horizontal, 34)
            .padding(.bottom, 26)

            VStack(spacing: 10) {
                Button {
                    Task { await backend.connect("filtered") }
                } label: {
                    Text(backend.snapshot?.connecting != nil ? language.t("Searching…") : language.t("Connect earbuds"))
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                }
                .buttonStyle(.borderedProminent)
                .disabled(backend.snapshot?.connecting != nil)

                Button {
                    Task { await backend.connect("all") }
                } label: {
                    Text(language.t("Show all devices"))
                        .font(.system(size: 17, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                }
                .buttonStyle(.bordered)
                .disabled(backend.snapshot?.connecting != nil)
            }
            .padding(.horizontal, 24)

            ErrorBanner()
                .padding(.horizontal, 24)
                .padding(.top, 12)
            Spacer(minLength: 18)
        }
        .background { AuraBackground().ignoresSafeArea() }
        .animation(.smooth, value: backend.snapshot?.connecting)
    }

    private func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16))
                .foregroundStyle(AppColor.accent)
                .frame(width: 24)
            Text(text)
                .font(.system(size: 14))
                .foregroundStyle(AppColor.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct AppMark: View {
    var body: some View {
        Image("studio-icon")
            .resizable()
            .scaledToFit()
            .frame(width: 96, height: 96)
            .shadow(color: .black.opacity(0.4), radius: 24)
    }
}

// MARK: - Device

private struct DeviceScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore
    let snapshot: NativeSnapshot
    @Binding var modelsOpen: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    BatteryOverview(snapshot: snapshot)

                    if snapshot.anc?.supported == true, let anc = snapshot.anc {
                        NoiseControlSection(anc: anc,
                                            pending: snapshot.pending["ancMode"] == true)
                    }

                    if let eq = snapshot.eq, !eq.presets.isEmpty {
                        EqPresetSection(eq: eq,
                                        pending: snapshot.pending["eqPreset"] == true)
                    }

                    if snapshot.chipset == "yfy" {
                        FindMySection(pending: snapshot.pending["findme"] == true)
                    }

                    if hasControls || snapshot.eqEditor != nil {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeading("Settings")
                            SettingsGroup {
                                if hasControls {
                                    NavigationLink {
                                        ControlsScreen(snapshot: snapshot)
                                    } label: {
                                        SettingsNavRow(title: language.t("Controls & Gestures"),
                                                       symbol: "hand.tap.fill",
                                                       tint: AppColor.accent)
                                    }
                                    .buttonStyle(.plain)
                                }
                                if snapshot.chipset == "yfy" {
                                    SettingsDivider()
                                    NavigationLink {
                                        BackupScreen(snapshot: snapshot)
                                    } label: {
                                        SettingsNavRow(title: language.t("Backup"),
                                                       symbol: "externaldrive.badge.icloud",
                                                       tint: .orange)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 18)
                        }
                    }

                    InfoSection(snapshot: snapshot)

                    ActionsSection()
                }
                .padding(.top, 6)
                .padding(.bottom, 34)
            }
            .background(Color.black.ignoresSafeArea())
            .scrollIndicators(.hidden)
            .refreshable { await backend.refreshBattery() }
            .contentMargins(.bottom, 96, for: .scrollContent)
            .contentMargins(.bottom, 96, for: .scrollContent)
        .navigationTitle(language.t("Controls"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        modelsOpen = true
                    } label: {
                        Image(systemName: "square.grid.2x2")
                    }
                    .accessibilityLabel(language.t("Compatible models"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LanguageMenu()
                }
            }
        }
    }

    private var hasControls: Bool {
        snapshot.controls?.contains { $0.value.supported } ?? false
    }
}

/// Earbud and case glyphs with thin battery rings, like the AirPods settings page.
/// The buds share one ring showing the lower of the two levels (FlyEQ's approach).
private struct BatteryOverview: View {
    let snapshot: NativeSnapshot

    // Measured from the 720-pixel reference: the AirPods art is ~160 px wide,
    // while the case is ~278 px wide (278 / 160 = 1.7375). This is a width ratio,
    // not a mandate that their frames or heights be identical.
    private static let caseToBudsWidthRatio: CGFloat = 278.0 / 160.0
    private static let budsWidth: CGFloat = 104
    private static let caseWidth: CGFloat = budsWidth * caseToBudsWidthRatio
    /// Measured from the reference screenshot (points on a 375 pt screen): the buds sit at a quarter of the width and
    /// the case at 70 %; the buds are centred on the case's midline; both rings share one line.
    private static let budsScreenFraction: CGFloat = 0.25
    private static let caseScreenFraction: CGFloat = 0.70
    private static let caseCenterY: CGFloat = 62.5
    private static let ringTopY: CGFloat = 108
    private static let blockHeight: CGFloat = 176

    var body: some View {
        let art = DeviceArtwork.forModel(snapshot.modelName)
        let hasCase = art?.caseImage != nil || (art == nil && (caseLevel != nil || snapshot.battery?.hasLR == true))
        GeometryReader { geo in
            let originX = geo.frame(in: .global).minX
            let screenWidth = UIScreen.main.bounds.width
            // Screen x converted into this block's coordinates.
            let budsX = hasCase ? Self.budsScreenFraction * screenWidth - originX : geo.size.width / 2
            let caseX = Self.caseScreenFraction * screenWidth - originX

            budsArt(art)
                .position(x: budsX, y: Self.caseCenterY)
            BatteryRing(level: budLevel, title: art?.isHeadset == true ? "Headset" : "Earbuds")
                .position(x: budsX, y: Self.ringTopY + 34)
            if hasCase {
                caseArt(art)
                    .position(x: caseX, y: Self.caseCenterY)
                BatteryRing(level: caseLevel, title: "Case")
                    .position(x: caseX, y: Self.ringTopY + 34)
            }
        }
        .frame(height: Self.blockHeight)
        .padding(.top, 18)
    }

    @ViewBuilder private func budsArt(_ art: DeviceArtwork.Set?) -> some View {
        if let art {
            Image(art.bud)
                .resizable()
                .scaledToFit()
                .frame(width: Self.budsWidth, height: 82)
        } else if snapshot.battery?.hasLR == true {
            HStack(spacing: 2) {
                Image(systemName: "airpods.pro").font(.system(size: 30, weight: .light))
                Image(systemName: "airpods.pro").font(.system(size: 30, weight: .light))
            }
            .foregroundStyle(.white)
        } else {
            Image(systemName: "headphones")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.white)
        }
    }

    @ViewBuilder private func caseArt(_ art: DeviceArtwork.Set?) -> some View {
        if let caseName = art?.caseImage {
            Image(caseName)
                .resizable()
                .scaledToFit()
                .frame(width: Self.caseWidth, height: 125)
        } else {
            Image(systemName: "earbuds.case")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.white)
                .frame(width: Self.budsWidth, height: 82)
        }
    }

    private var budLevel: (percent: Int, charging: Bool)? {
        guard let battery = snapshot.battery else { return nil }
        if battery.hasLR {
            let levels = [battery.left, battery.right].compactMap(\.self)
            guard let worst = levels.min() else { return nil }
            let charging = (snapshot.batteryCharging?.left ?? false)
                || (snapshot.batteryCharging?.right ?? false)
            return (worst, charging)
        }
        guard let primary = battery.primary else { return nil }
        return (primary, false)
    }

    private var caseLevel: (percent: Int, charging: Bool)? {
        guard let battery = snapshot.battery, let percent = battery.case else { return nil }
        return (percent, snapshot.batteryCharging?.`case` ?? false)
    }
}

private struct BatteryRing: View {
    @EnvironmentObject private var language: LanguageStore
    let level: (percent: Int, charging: Bool)?
    let title: String

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(AppColor.capsule, lineWidth: 3)
                if let level {
                    Circle()
                        .trim(from: 0, to: CGFloat(min(100, max(0, level.percent))) / 100)
                        .stroke(AppColor.battery(level.percent),
                                style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                if level?.charging == true {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(AppColor.battery(level?.percent ?? 100))
                        .frame(width: 16, height: 16)
                        .background(AppColor.card, in: Circle())
                }
            }
            .frame(width: 42, height: 42)
            .animation(.smooth, value: level?.percent)
            Text(level.map { "\($0.percent)%" } ?? "–")
                .font(.system(size: 16))
                .foregroundStyle(AppColor.secondaryText)
                .contentTransition(.numericText())
                .frame(height: 22)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(language.t(title))
        .accessibilityValue(level.map { "\($0.percent)%" } ?? language.t("Unknown"))
    }
}

/// Noise control: the four-way icon capsule with labels underneath.
private struct NoiseControlSection: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore
    let anc: NativeSnapshot.NativeAnc
    let pending: Bool

    private struct Mode: Identifiable {
        let id: String
        let symbol: String
        let label: String
    }

    private var modes: [Mode] {
        var all = [
            Mode(id: "off", symbol: "listening-off", label: "Off"),
            Mode(id: "transparency", symbol: "listening-transparency", label: "Transparency"),
        ]
        if anc.adaptiveSupported {
            all.append(Mode(id: "adaptive", symbol: "listening-adaptive", label: "Adaptive"))
        }
        all.append(Mode(id: "anc", symbol: "listening-anc", label: "Noise Cancellation"))
        return all
    }

    @Namespace private var selectionSpace

    /// "Transparency" stays whole when it fits its column; only then does it break at the hyphen.
    @ViewBuilder private func modeLabel(_ mode: Mode) -> some View {
        if mode.id == "transparency", language.t("Transparency") == "Transparency" {
            ViewThatFits(in: .horizontal) {
                Text("Transparency").lineLimit(1).fixedSize()
                Text("Trans-\nparency")
            }
        } else {
            Text(language.t(mode.label))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading("Listening Mode")
            VStack(spacing: 8) {
                GlassGroup {
                HStack(spacing: 0) {
                    ForEach(modes) { mode in
                        let selected = (backend.picks["anc"] ?? anc.mode) == mode.id
                        Button {
                            backend.pick("anc", mode.id, send: { await backend.setAncMode(mode.id) }, confirmed: { backend.snapshot?.anc?.mode == mode.id })
                        } label: {
                            Image(mode.symbol)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 20, height: 20)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                            .frame(height: 56)
                                .background {
                                    if selected {
                                        if #available(iOS 26, *) {
                                            Capsule().fill(Color.clear)
                                                .glassEffect(.regular.interactive(), in: .capsule)
                                                .glassEffectID("selection", in: selectionSpace)
                                                .padding(2)
                                        } else {
                                            Capsule().fill(Color.black).padding(2)
                                                .matchedGeometryEffect(id: "selection", in: selectionSpace)
                                        }
                                    }
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(language.t(mode.label))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                }
                .modifier(GlassCapsule(fill: AppColor.capsule))
                .animation(.smooth(duration: 0.35), value: backend.picks["anc"] ?? anc.mode)

                HStack(alignment: .top, spacing: 2) {
                    ForEach(modes) { mode in
                        modeLabel(mode)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, 16)
            .sensoryFeedback(.selection, trigger: backend.picks["anc"] ?? anc.mode)
            if backend.pickSpinning.contains("anc") {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(language.t("Applying…"))
                        .font(.system(size: 13))
                        .foregroundStyle(AppColor.secondaryText)
                }
                .padding(.horizontal, 38)
            }
        }
    }
}

/// Built-in EQ presets as menu-style rows with a checkmark column.
private struct EqPresetSection: View {
    @EnvironmentObject private var backend: StudioBackend
    let eq: NativeSnapshot.NativeEq
    let pending: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading("Equalizer")
            SettingsGroup {
                ForEach(eq.presets) { preset in
                    let selected = (backend.picks["eq"].flatMap(Int.init) ?? eq.current) == preset.id
                    Button {
                        backend.pick("eq", String(preset.id), send: { await backend.setEqPreset(preset.id) }, confirmed: { backend.snapshot?.eq?.current == preset.id })
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .frame(width: 16)
                                .opacity(selected ? 1 : 0)
                            Image(systemName: "waveform.path.ecg")
                                .frame(width: 22)
                                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(AppColor.secondaryText))
                            Text(preset.label)
                                .font(.system(size: 16, weight: selected ? .semibold : .regular))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if backend.pickSpinning.contains("eq"), !selected {
                                ProgressView().controlSize(.small)
                            }
                            if selected {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(AppColor.good)
                            }
                        }
                        .padding(.leading, 20)
                        .padding(.trailing, 18)
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if preset.id != eq.presets.last?.id {
                        SettingsDivider(leading: 58)
                    }
                }
            }
            .padding(.horizontal, 18)
            .sensoryFeedback(.selection, trigger: eq.current)
        }
    }
}

/// Find My Buds: chime one or both buds (Airoha RACE only).
private struct FindMySection: View {
    @EnvironmentObject private var backend: StudioBackend
    let pending: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading("Find My Buds")
            SettingsGroup {
                SettingsActionRow(title: "Ring left bud", symbol: "airpodpro.left", tint: .green) {
                    Task { await backend.findBuds(true, target: "left") }
                }
                SettingsDivider()
                SettingsActionRow(title: "Ring both buds", symbol: "airpods.pro", tint: .green) {
                    Task { await backend.findBuds(true, target: "both") }
                }
                SettingsDivider()
                SettingsActionRow(title: "Ring right bud", symbol: "airpodpro.right", tint: .green) {
                    Task { await backend.findBuds(true, target: "right") }
                }
                SettingsDivider()
                SettingsActionRow(title: pending ? "Ringing…" : "Stop ringing", symbol: "stop.circle", tint: .red) {
                    Task { await backend.findBuds(false, target: "both") }
                }
            }
            .padding(.horizontal, 18)
            .disabled(pending)
        }
    }
}

private struct InfoSection: View {
    let snapshot: NativeSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading("About")
            SettingsGroup {
                SettingsValueRow(title: "Model", value: snapshot.modelName ?? "Not reported")
                SettingsDivider(leading: 23)
                SettingsValueRow(title: "Chipset", value: snapshot.chipLabel ?? snapshot.chipset ?? "Not reported")
                SettingsDivider(leading: 23)
                SettingsValueRow(title: "Firmware", value: snapshot.firmware ?? "Not reported")
                SettingsDivider(leading: 23)
                SettingsValueRow(title: "SDK", value: snapshot.sdk ?? "Not reported")
                SettingsDivider(leading: 23)
                SettingsValueRow(title: "Transport", value: transportLabel)
            }
            .padding(.horizontal, 18)
        }
    }

    private var transportLabel: String {
        switch snapshot.kind {
        case "webbluetooth": "Bluetooth LE"
        case "webserial": "USB serial"
        case "bridge": "Mac bridge"
        case "demo": "Demo"
        case .some(let other): other
        case nil: "Not reported"
        }
    }
}

private struct ActionsSection: View {
    @EnvironmentObject private var backend: StudioBackend

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading("Device")
            SettingsGroup {
                SettingsActionRow(title: "Refresh battery", symbol: "battery.100percent", tint: .green) {
                    Task { await backend.refreshBattery() }
                }
                SettingsDivider()
                SettingsActionRow(title: "Disconnect", symbol: nil, tint: AppColor.low) {
                    Task { await backend.disconnect() }
                }
            }
            .padding(.horizontal, 18)
            ErrorBanner()
                .padding(.horizontal, 18)
                .padding(.top, 4)
        }
    }
}

// MARK: - Controls sub-page

/// The web Controls tab, reduced to the controls a native toggle/picker can drive.
/// Rows for unsupported keys never appear, mirroring the web's per-chipset gating.
private struct ControlsScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore
    let snapshot: NativeSnapshot

    /// Optimistic values between tap and the next snapshot arriving.
    @State private var overrides: [String: NativeControl.Value] = [:]
    @State private var pending: Set<String> = []
    /// Pending for longer than a moment: only then does the row show a spinner.
    @State private var spinning: Set<String> = []
    @State private var generation: [String: Int] = [:]

    var body: some View {
        List {
            let toggles = activeToggles
            if !toggles.isEmpty {
                Section {
                    ForEach(toggles, id: \.key) { row in
                        toggleRow(row)
                    }
                } header: {
                    Text(language.t("Features"))
                } footer: {
                    if toggles.contains(where: { $0.key == "caseChime" }) {
                        caseChimeInstructions
                    }
                }
            }

            if ancFilterControl != nil, snapshot.ancMode == "anc" {
                Section(language.t("ANC Scene")) {
                    segmentedRow(key: "ancFilter",
                                 title: language.t("ANC filter"),
                                 options: ancFilterOptions,
                                 symbol: "waveform.badge.magnifyingglass")
                }
            }

            let pickers = activePickers
            if !pickers.isEmpty {
                Section(language.t("Gestures & Timing")) {
                    ForEach(pickers, id: \.key) { picker in
                        segmentedRow(key: picker.key,
                                     title: picker.title,
                                     options: picker.options,
                                     symbol: picker.symbol)
                    }
                }
            }

            let sliders = activeSliders
            if !sliders.isEmpty {
                Section(language.t("Sensitivity")) {
                    ForEach(sliders, id: \.key) { slider in
                        sliderRow(slider)
                    }
                }
            }

            if toggles.isEmpty && pickers.isEmpty && sliders.isEmpty && ancFilterControl == nil {
                Section {
                    Text(language.t("No controls are writable on this chipset."))
                        .foregroundStyle(AppColor.secondaryText)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black.ignoresSafeArea())
        .contentMargins(.bottom, 96, for: .scrollContent)
        .navigationTitle(language.t("Controls & Gestures"))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// What a row shows: the value the user just set, until the buds report it back.
    private func current(_ key: String) -> NativeControl.Value? {
        overrides[key] ?? control(for: key)?.value
    }

    // MARK: Row models

    private struct ToggleRowModel {
        let key: String
        let title: String
        let symbol: String
    }

    private struct PickerRowModel {
        let key: String
        let title: String
        let symbol: String
        let options: [(value: NativeControl.Value, label: String)]
    }

    private struct SliderRowModel {
        let key: String
        let title: String
        let range: ClosedRange<Double>
    }

    private static let toggleModels: [ToggleRowModel] = [
        ToggleRowModel(key: "popupEnabled", title: "Show popup", symbol: "iphone.gen3.radiowaves.left.and.right"),
        ToggleRowModel(key: "adaptiveAnc", title: "Adaptive ANC", symbol: "sparkles"),
        ToggleRowModel(key: "vividTransparency", title: "Vivid transparency", symbol: "circle.lefthalf.filled"),
        ToggleRowModel(key: "windNoiseReduction", title: "Wind noise reduction", symbol: "wind"),
        ToggleRowModel(key: "conversationAwareness", title: "Conversation awareness", symbol: "waveform"),
        ToggleRowModel(key: "inEarDetection", title: "In-ear detection", symbol: "ear"),
        ToggleRowModel(key: "caseChime", title: "Case chime", symbol: "speaker.wave.2"),
        ToggleRowModel(key: "heySiri", title: "Hey Siri", symbol: "mic"),
        ToggleRowModel(key: "gameMode", title: "Game mode", symbol: "bolt.fill"),
        ToggleRowModel(key: "touchWhileWorn", title: "Touch only when worn", symbol: "hand.tap"),
        ToggleRowModel(key: "headGestures", title: "Head gestures", symbol: "gyroscope"),
    ]

    private static let pressSpeedOptions: [(value: NativeControl.Value, label: String)] = [
        (.number(0), "Default"), (.number(1), "Slow"), (.number(2), "Slowest"),
    ]

    private static let holdOptions: [(value: NativeControl.Value, label: String)] = [
        (.number(0), "Default"), (.number(1), "Shorter"), (.number(2), "Shortest"),
    ]

    private static let windOptions: [(value: NativeControl.Value, label: String)] = [
        (.number(0), "Low"), (.number(1), "Medium"), (.number(2), "High"),
    ]

    private static let headTrackingOptions: [(value: NativeControl.Value, label: String)] = [
        (.string("off"), "Off"), (.string("fixed"), "Fixed"), (.string("head-tracked"), "Head Tracked"),
    ]

    private var activeToggles: [ToggleRowModel] {
        Self.toggleModels.filter { model in
            control(for: model.key)?.supported == true && control(for: model.key)?.value.boolValue != nil
        }
    }

    private var activePickers: [PickerRowModel] {
        var models: [PickerRowModel] = []
        if let tracking = control(for: "headTracking"), tracking.supported,
           tracking.value.stringValue != nil {
            models.append(PickerRowModel(key: "headTracking", title: "Head Tracking", symbol: "gyroscope",
                                         options: Self.headTrackingOptions))
        }
        if let speed = control(for: "pressSpeed"), speed.supported {
            models.append(PickerRowModel(key: "pressSpeed", title: "Press Speed", symbol: "speedometer",
                                         options: Self.pressSpeedOptions))
        }
        if let hold = control(for: "holdDuration"), hold.supported {
            models.append(PickerRowModel(key: "holdDuration", title: "Press & Hold Duration", symbol: "timer",
                                         options: Self.holdOptions))
        }
        if let wind = control(for: "windSensitivity"), wind.supported {
            models.append(PickerRowModel(key: "windSensitivity", title: "Wind Sensitivity", symbol: "wind",
                                         options: Self.windOptions))
        }
        return models
    }

    private var activeSliders: [SliderRowModel] {
        var models: [SliderRowModel] = []
        for (key, title) in [("pressSensitivityL", "Press Sensitivity · Left"),
                             ("pressSensitivityR", "Press Sensitivity · Right"),
                             ("inEarSensitivityL", "In-Ear Sensitivity · Left"),
                             ("inEarSensitivityR", "In-Ear Sensitivity · Right")] {
            if let control = control(for: key), control.supported, control.value.numberValue != nil {
                models.append(SliderRowModel(key: key, title: title, range: 0...100))
            }
        }
        return models
    }

    private var caseChimeInstructions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(language.t("Instructions:"))
            Text(language.t("1. Place earbuds in the case, keep the case lid open and wait for the case light to turn off."))
            Text(language.t("2. Flycc enables/disables the case sound control button."))
            Text(language.t("3. Pull out earbuds while keeping the case lid open, wait for more than 2 seconds to re-enter the case, and wait for the case light to turn off before the setting takes effect."))
        }
        .font(.system(size: 13))
        .foregroundStyle(AppColor.secondaryText)
    }

    private var ancFilterControl: NativeControl? {
        guard let control = control(for: "ancFilter"), control.supported else { return nil }
        return control
    }

    private var ancFilterOptions: [(value: NativeControl.Value, label: String)] {
        snapshot.ancSceneKind == "deep"
            ? [(.number(1), "Deep"), (.number(2), "Balanced"), (.number(3), "Mild")]
            : [(.number(1), "Default"), (.number(2), "Indoor"), (.number(3), "Outdoor")]
    }

    private func control(for key: String) -> NativeControl? {
        if let override = overrides[key] {
            return NativeControl(supported: true, value: override)
        }
        return snapshot.controls?[key]
    }

    // MARK: Rows

    private func toggleRow(_ model: ToggleRowModel) -> some View {
        let isPending = spinning.contains(model.key)
        return HStack(spacing: 14) {
            Image(systemName: model.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 26)
            Text(language.t(model.title))
                .font(.system(size: 16))
                .foregroundStyle(.white)
            Spacer(minLength: 8)
            if isPending {
                ProgressView().controlSize(.small)
            }
            Toggle(language.t(model.title), isOn: Binding(
                get: { current(model.key)?.boolValue ?? false },
                set: { write(model.key, .bool($0)) }
            ))
            .labelsHidden()
            .tint(.green)
        }
        .padding(.vertical, 4)
    }

    private func segmentedRow(key: String,
                              title: String,
                              options: [(value: NativeControl.Value, label: String)],
                              symbol: String) -> some View {
        let isPending = spinning.contains(key)
        let fallback = options.first!.value
        let selection = Binding<NativeControl.Value>(
            get: { current(key) ?? fallback },
            set: { write(key, $0) }
        )
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 26)
                Text(language.t(title))
                    .font(.system(size: 16))
                    .foregroundStyle(.white)
                Spacer()
                if isPending { ProgressView().controlSize(.small) }
            }
            Picker(language.t(title), selection: selection) {
                ForEach(options, id: \.label) { option in
                    Text(language.t(option.label)).tag(option.value)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(.vertical, 6)
    }

    private func sliderRow(_ model: SliderRowModel) -> some View {
        let isPending = spinning.contains(model.key)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 26)
                Text(language.t(model.title))
                    .font(.system(size: 16))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(Int(current(model.key)?.numberValue ?? 0))%")
                    .font(.system(size: 14))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(AppColor.secondaryText)
                if isPending { ProgressView().controlSize(.small) }
            }
            SensitivitySlider(
                value: current(model.key)?.numberValue ?? 0,
                range: model.range,
                onChange: { write(model.key, .number($0), deferred: true) },
                onRelease: { write(model.key, .number($0)) }
            )
        }
        .padding(.vertical, 6)
    }

    /// Slider changes are sent while the finger moves, at a short debounce interval. Release cancels
    /// the pending timer and sends the final value immediately.
    private func write(_ key: String, _ value: NativeControl.Value, deferred: Bool = false) {
        if deferred {
            sliderCommitter[key] = value
            sliderCommitTasks[key]?.cancel()
            let task = Task {
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard !Task.isCancelled else { return }
                commit(key, sliderCommitter[key] ?? value)
            }
            sliderCommitTasks[key] = task
        } else {
            sliderCommitTasks[key]?.cancel()
            sliderCommitTasks[key] = nil
            commit(key, value)
        }
    }

    @State private var sliderCommitter: [String: NativeControl.Value] = [:]
    @State private var sliderCommitTasks: [String: Task<Void, Never>] = [:]

    private func commit(_ key: String, _ value: NativeControl.Value) {
        // The row shows the new value at once; the spinner follows only if the buds take a moment.
        let token = (generation[key] ?? 0) + 1
        generation[key] = token
        overrides[key] = value
        pending.insert(key)
        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            if generation[key] == token, pending.contains(key) { spinning.insert(key) }
        }
        Task {
            await backend.setControl(key, value)
            for _ in 0..<30 {
                if let reported = backend.snapshot?.controls?[key]?.value, Self.matches(reported, value) { break }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            // A newer change to this key owns the row now; leave its state alone.
            guard generation[key] == token else { return }
            pending.remove(key)
            spinning.remove(key)
            overrides[key] = nil
        }
    }

    /// Numbers within a unit count as the same value: the buds round to whole steps.
    private static func matches(_ reported: NativeControl.Value, _ sent: NativeControl.Value) -> Bool {
        if let a = reported.numberValue, let b = sent.numberValue { return abs(a - b) <= 1 }
        return reported == sent
    }
}

// MARK: - Identity tab

/// Device passport plus Bluetooth-name and serial edits with read-back verification.
private struct IdentityScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore

    private enum Field: String, Identifiable {
        case btName, serialCase, serialLeft, serialRight
        var id: String { rawValue }

        var title: String {
            switch self {
            case .btName: "Bluetooth Name"
            case .serialCase: "Case Serial"
            case .serialLeft: "Left Serial"
            case .serialRight: "Right Serial"
            }
        }
    }

    @State private var editing: Field?
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let snapshot = backend.snapshot, snapshot.connected {
                        if let identity = snapshot.identity {
                            identityGroup(snapshot: snapshot, identity: identity)
                        }
                        InfoSection(snapshot: snapshot)
                    } else {
                        Text(language.t("Connect your earbuds in Studio to see identity details."))
                            .font(.system(size: 15))
                            .foregroundStyle(AppColor.secondaryText)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 32)
                            .padding(.top, 40)
                    }
                }
                .padding(.top, 12)
            }
            .background(Color.black.ignoresSafeArea())
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, 96, for: .scrollContent)
            .contentMargins(.bottom, 96, for: .scrollContent)
        .navigationTitle(language.t("Identity"))
            .navigationBarTitleDisplayMode(.inline)
            .alert(language.t(editing?.title ?? "Edit"), isPresented: Binding(
                get: { editing != nil },
                set: { if !$0 { editing = nil } }
            )) {
                TextField(language.t(editing == .btName ? "New name" : "New serial"), text: $draft)
                Button(language.t("Save")) { commitEdit() }
                Button(language.t("Cancel"), role: .cancel) {}
            } message: {
                Text(editing == .btName
                     ? language.t("1–32 UTF-8 bytes. Verified by read-back after writing.")
                     : language.t("Printable ASCII only. Verified by read-back after writing."))
            }
        }
    }

    private func identityGroup(snapshot: NativeSnapshot, identity: NativeSnapshot.NativeIdentity) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading("Identity")
            SettingsGroup {
                editRow(field: .btName, title: "Bluetooth Name",
                        value: identity.btName, pending: snapshot.pending["btName"] == true)
                SettingsDivider(leading: 23)
                if identity.serial != nil {
                    editRow(field: .serialCase, title: "Case Serial",
                            value: identity.serial, pending: snapshot.pending["serial"] == true)
                    SettingsDivider(leading: 23)
                }
                if identity.serialLeft != nil {
                    editRow(field: .serialLeft, title: "Left Serial",
                            value: identity.serialLeft, pending: snapshot.pending["serial"] == true)
                    SettingsDivider(leading: 23)
                }
                if identity.serialRight != nil {
                    editRow(field: .serialRight, title: "Right Serial",
                            value: identity.serialRight, pending: snapshot.pending["serial"] == true)
                    SettingsDivider(leading: 23)
                }
            }
            .padding(.horizontal, 18)

            if identity.nameMismatch {
                Label(language.t("The buds report different names — edit the name to repair both copies."),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppColor.warn)
                    .padding(.horizontal, 38)
            }

            Text(language.t("Writes are verified by reading the value back from the buds. The iPhone picks up the new name after reconnecting."))
                .font(.system(size: 13))
                .foregroundStyle(AppColor.headingText)
                .padding(.horizontal, 38)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func editRow(field: Field, title: String, value: String?, pending: Bool) -> some View {
        Button {
            draft = value ?? ""
            editing = field
        } label: {
            HStack(spacing: 12) {
                Text(language.t(title)).foregroundStyle(.white)
                Spacer(minLength: 8)
                if pending {
                    ProgressView().controlSize(.small)
                }
                Text(language.t(value ?? "Not set"))
                    .foregroundStyle(AppColor.secondaryText)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 13))
                    .foregroundStyle(AppColor.accent)
            }
            .font(.system(size: 16))
            .padding(.leading, 20)
            .padding(.trailing, 18)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(pending)
    }

    private func commitEdit() {
        guard let field = editing else { return }
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        Task {
            switch field {
            case .btName: await backend.setBluetoothName(value)
            case .serialCase: await backend.setSerial("case", value)
            case .serialLeft: await backend.setSerial("left", value)
            case .serialRight: await backend.setSerial("right", value)
            }
        }
        editing = nil
    }
}

// MARK: - Lab tab

private struct LabScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    var body: some View {
        NavigationStack {
            Group {
                if let snapshot = backend.snapshot {
                    labList(snapshot: snapshot, logs: snapshot.logs)
                } else {
                    ContentUnavailableView(language.t("Starting Studio…"),
                                           systemImage: "flask",
                                           description: Text(language.t("The Lab tools wake up with the Studio backend.")))
                }
            }
            .background(Color.black.ignoresSafeArea())
            .contentMargins(.bottom, 96, for: .scrollContent)
            .contentMargins(.bottom, 96, for: .scrollContent)
        .navigationTitle(language.t("Advanced"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(language.t("Clear"), systemImage: "trash") {
                        Task { await backend.clearLogs() }
                    }
                    .disabled(backend.snapshot?.logs.isEmpty ?? true)
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .background(AppColor.card, in: Circle())
                }
            }
        }
    }

    @ViewBuilder
    private func labList(snapshot: NativeSnapshot, logs: [NativeSnapshot.NativeLogLine]) -> some View {
        let yfy = snapshot.chipset == "yfy"
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionHeading("Tools")
                SettingsGroup {
                NavigationLink {
                    NvkeyInspectorScreen(snapshot: snapshot)
                } label: {
                        LabToolRow(title: "NVKEY Inspector", symbol: "memorychip", tint: AppColor.accent)
                }
                .buttonStyle(.plain)
                .disabled(!yfy)
                SettingsDivider(leading: 58)

                NavigationLink {
                    FlashDumpScreen(snapshot: snapshot)
                } label: {
                        LabToolRow(title: "Flash Dumper (read-only)", symbol: "internaldrive", tint: .green)
                }
                .buttonStyle(.plain)
                .disabled(!yfy)
                }
                .padding(.horizontal, 18)

                if !yfy, snapshot.connected {
                    Text(language.t("The Lab tools need a TigerBuilder / Airoha (YFY) connection."))
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.secondaryText)
                        .padding(.horizontal, 38)
                }

            if logs.isEmpty {
                    Text(language.t("No packets yet — connect your earbuds to see RACE traffic."))
                        .font(.system(size: 13))
                        .foregroundStyle(AppColor.secondaryText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 38)
                        .padding(.top, 8)
            } else {
                SectionHeading("Packets")
                SettingsGroup {
                    ForEach(logs.reversed()) { line in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 8) {
                                Text(Self.time.string(from: Date(timeIntervalSince1970: line.ts / 1000)))
                                    .monospacedDigit()
                                Text(line.dir.uppercased())
                                    .fontWeight(.semibold)
                                    .foregroundStyle(line.dir == "tx" ? AppColor.warn : AppColor.good)
                                Text(String(format: "%04X", line.cmd))
                            }
                            .font(.system(size: 12, weight: .medium))
                            Text(line.hex)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(AppColor.secondaryText)
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                    }
                }
                .padding(.horizontal, 18)
            }
        }
        }
        .padding(.top, 18)
        .padding(.bottom, 34)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
        .contentMargins(.bottom, 96, for: .scrollContent)
    }
}

// MARK: - Shared components

/// Earbuds icon, device name and a live connection dot.
private struct StatusHeader: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore

    private var connecting: Bool { backend.snapshot?.connecting != nil }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: DeviceArtwork.headerSymbol(backend.snapshot?.modelName))
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(connecting ? AppColor.secondaryText : AppColor.accent)
                .symbolEffect(.pulse, isActive: connecting)
                .frame(width: 42, height: 42)
                .background(AppColor.card, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(deviceName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle()
                        .fill(connecting ? AppColor.warn : AppColor.good)
                        .frame(width: 6, height: 6)
                    Text(language.t(connecting ? "Searching…" : "Connected"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppColor.secondaryText)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
        .animation(.smooth, value: connecting)
        .accessibilityElement(children: .combine)
    }

    private var deviceName: String {
        backend.snapshot?.modelName ?? language.t("AirReps earbuds")
    }
}

private struct ErrorBanner: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore

    var body: some View {
        if let error = displayError {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(AppColor.warn)
                Text(localizedError(error))
                    .font(.system(size: 13, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    backend.dismissedError = displayError
                    backend.lastError = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(AppColor.secondaryText)
                .accessibilityLabel(language.t("Dismiss error"))
            }
            .padding(12)
            .background(AppColor.warn.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private var displayError: String? {
        let error = backend.lastError ?? backend.snapshot?.connectError
        return error == backend.dismissedError ? nil : error
    }

    /// Connection errors arrive from the web transport in English. Translate the known timeout
    /// message here so the banner follows the in-app language switch without changing the web app.
    private func localizedError(_ message: String) -> String {
        let timeoutPrefix = "BLE GATT connection timed out after "
        if message.hasPrefix(timeoutPrefix) {
            let tail = message.dropFirst(timeoutPrefix.count)
            let seconds = Int(tail.prefix(while: { $0.isNumber })) ?? 15
            let hintKey = "Put the earbuds in pairing mode (both buds in the case, lid open) or disconnect them in this device’s Bluetooth settings, then retry."
            let hint = language.t(hintKey)
            return language.format(
                "BLE GATT connection timed out after %d s while waiting for the browser to connect (before Airoha service discovery). %@",
                seconds, hint
            )
        }
        return language.t(message)
    }
}

private struct SectionHeading: View {
    @EnvironmentObject private var language: LanguageStore
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(language.t(text))
            .font(.system(size: 14, weight: .semibold))
            .tracking(0.1)
            .foregroundStyle(AppColor.headingText)
            .padding(.horizontal, 20)
    }
}

private struct SettingsGroup<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .background(AppColor.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct SettingsValueRow: View {
    @EnvironmentObject private var language: LanguageStore
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 12) {
            Text(language.t(title)).foregroundStyle(.white)
            Spacer(minLength: 8)
            Text(language.t(value))
                .foregroundStyle(AppColor.secondaryText)
                .multilineTextAlignment(.trailing)
        }
        .font(.system(size: 16))
        .padding(.leading, 20)
        .padding(.trailing, 18)
        .padding(.vertical, 16)
    }
}

private struct SettingsActionRow: View {
    @EnvironmentObject private var language: LanguageStore
    let title: String
    let symbol: String?
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack(spacing: 16) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 28, height: 28)
                        .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 7))
                }
                Text(language.t(title))
                    .font(.system(size: 16))
                    .foregroundStyle(tint)
                Spacer()
                if symbol != nil {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.gray)
                }
            }
            .padding(.leading, 20)
            .padding(.trailing, 18)
            .frame(height: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(NativePressFeedbackButtonStyle())
    }
}

private struct SettingsDivider: View {
    var leading: CGFloat = 20

    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.12))
            .frame(height: 0.5)
            .padding(.leading, leading)
    }
}

private struct NativePressFeedbackButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? AppColor.accent.opacity(0.12) : Color.clear)
            .scaleEffect(configuration.isPressed ? 0.992 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Navigation row label: tinted symbol in a dark square, title, chevron.
private struct SettingsNavRow: View {
    @EnvironmentObject private var language: LanguageStore
    let title: String
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 7))
            Text(language.t(title))
                .font(.system(size: 16))
                .foregroundStyle(.white)
            Spacer()
        }
        .padding(.leading, 20)
        .padding(.trailing, 18)
        .frame(height: 56)
        .contentShape(Rectangle())
    }
}

private struct LabToolRow: View {
    @EnvironmentObject private var language: LanguageStore
    let title: String
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 7))
            Text(language.t(title))
                .font(.system(size: 16))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.gray)
        }
        .padding(.leading, 20)
        .padding(.trailing, 18)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

/// Web toasts rendered as bottom cards, FlyEQ undo-toast style.
private struct ToastOverlay: View {
    @EnvironmentObject private var backend: StudioBackend
    /// Hidden at once on tap, so the X responds even if the bridge reply is slow.
    @State private var dismissedToasts: Set<Int> = []
    private var visibleToasts: [NativeSnapshot.NativeToast] {
        (backend.snapshot?.toasts ?? []).filter { !dismissedToasts.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 8) {
            ForEach(visibleToasts) { toast in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: symbol(for: toast.tone))
                        .foregroundStyle(color(for: toast.tone))
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(toast.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                        if let body = toast.body, !body.isEmpty {
                            Text(body)
                                .font(.system(size: 12))
                                .foregroundStyle(AppColor.secondaryText)
                        }
                    }
                    Spacer(minLength: 0)
                    Button {
                        _ = dismissedToasts.insert(toast.id)
                        Task { await backend.dismissToast(toast.id) }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(AppColor.secondaryText)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(14)
                .background(AppColor.card.opacity(0.98), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16)
        .animation(.smooth, value: visibleToasts.count)
    }

    private func symbol(for tone: String) -> String {
        switch tone {
        case "success": "checkmark.circle.fill"
        case "error": "exclamationmark.circle.fill"
        case "warning": "exclamationmark.triangle.fill"
        default: "info.circle.fill"
        }
    }

    private func color(for tone: String) -> Color {
        switch tone {
        case "success": AppColor.good
        case "error": AppColor.low
        case "warning": AppColor.warn
        default: AppColor.accent
        }
    }
}


// MARK: - EQ tab

/// The web EQ tab. Editing needs a connected YFY (Airoha) device, as in the web app.
private struct EqTab: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore

    var body: some View {
        NavigationStack {
            Group {
                if let snapshot = backend.snapshot, snapshot.connected, let editor = snapshot.eqEditor {
                    EqEditorScreen(editor: editor, pending: snapshot.pending["eqEditor"] == true)
                } else if backend.snapshot?.connected == true {
                    unsupported
                } else {
                    placeholder("Connect your earbuds in Studio to edit EQ.")
                }
            }
            .contentMargins(.bottom, 96, for: .scrollContent)
            .contentMargins(.bottom, 96, for: .scrollContent)
        .navigationTitle(language.t("EQ"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var unsupported: some View {
        placeholder("This earbud model has no parametric EQ editor. Use the EQ presets on the Controls tab.")
    }

    /// Same top-aligned placement as the Identity tab's placeholder: its ScrollView adds 12 pt and the
    /// text adds 40 pt, so this ScrollView's text needs the full 52 pt.
    private func placeholder(_ text: String) -> some View {
        ScrollView {
            Text(language.t(text))
                .font(.system(size: 15))
                .foregroundStyle(AppColor.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 32)
                .padding(.top, 52)
        }
    }
}

// MARK: - Firmware tab

/// Shows what the buds report. Firmware flashing is not in the iOS app yet; the web app still does it.
private struct FirmwareScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let snapshot = backend.snapshot, snapshot.connected {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeading("Firmware")
                            SettingsGroup {
                                SettingsValueRow(title: "Model", value: snapshot.modelName ?? "Not reported")
                                SettingsDivider(leading: 23)
                                SettingsValueRow(title: "Chipset", value: snapshot.chipLabel ?? snapshot.chipset ?? "Not reported")
                                SettingsDivider(leading: 23)
                                SettingsValueRow(title: "Firmware version", value: snapshot.firmware ?? "Not reported")
                            }
                            .padding(.horizontal, 18)
                        }
                        Text(language.t("Firmware updates are only available in the web app for now. The iOS app does not write firmware."))
                            .font(.system(size: 13))
                            .foregroundStyle(AppColor.secondaryText)
                            .padding(.horizontal, 38)
                    } else {
                        Text(language.t("Connect your earbuds in Studio to see firmware details."))
                            .font(.system(size: 15))
                            .foregroundStyle(AppColor.secondaryText)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 32)
                            .padding(.top, 40)
                    }
                }
                .padding(.top, 12)
            }
            .background(Color.black.ignoresSafeArea())
            .scrollIndicators(.hidden)
            .contentMargins(.bottom, 96, for: .scrollContent)
            .contentMargins(.bottom, 96, for: .scrollContent)
        .navigationTitle(language.t("Firmware"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}


/// Slider that tracks the finger locally and forwards changes to the buds while dragging.
private struct SensitivitySlider: View {
    let value: Double
    let range: ClosedRange<Double>
    let onChange: (Double) -> Void
    let onRelease: (Double) -> Void

    @State private var dragValue: Double?

    var body: some View {
        Slider(value: Binding(
            get: { dragValue ?? value },
            set: { newValue in
                dragValue = newValue
                onChange(newValue)
            }
        ), in: range, onEditingChanged: { editing in
            if !editing, let final = dragValue {
                onRelease(final)
                dragValue = nil
            }
        })
        .tint(.green)
    }
}

/// Liquid Glass on iOS 26 and later: the group's glass elements blend and morph together. Earlier systems get
/// the plain content.
private struct GlassGroup<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 0) { content }
        } else {
            content
        }
    }
}

/// A capsule of Liquid Glass on iOS 26 and later; the solid fill before that.
private struct GlassCapsule: ViewModifier {
    let fill: Color

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(fill, in: Capsule())
        }
    }
}
