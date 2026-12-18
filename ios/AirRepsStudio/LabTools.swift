import SwiftUI

/// YFY-only guard shared by the Lab tools.
private func isYfy(_ snapshot: NativeSnapshot?) -> Bool {
    snapshot?.chipset == "yfy"
}

/// Identity NVKEYs (0xFB00–0xFB24): a careless write can rewrite the buds' serials.
private func isIdentityNvkey(_ key: Int) -> Bool {
    key >= 0xFB00 && key <= 0xFB24
}

private func parseNvkeyId(_ text: String) -> Int? {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
        .lowercased()
        .replacingOccurrences(of: "^0x", with: "", options: .regularExpression)
    guard trimmed.count >= 1, trimmed.count <= 4 else { return nil }
    return Int(trimmed, radix: 16)
}

private func nvkeyHex(_ key: Int) -> String {
    String(format: "0x%04X", key)
}

// MARK: - NVKEY inspector

struct NvkeyInspectorScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore
    let snapshot: NativeSnapshot

    private struct QuickKey: Identifiable {
        let id: Int
        let label: String
    }

    private static let quickKeys: [QuickKey] = [
        QuickKey(id: 0xFB01, label: "Serial"),
        QuickKey(id: 0xFC06, label: "FW Version"),
        QuickKey(id: 0xFC08, label: "FC08"),
        QuickKey(id: 0xFC0C, label: "FC0C"),
        QuickKey(id: 0xF204, label: "AAC Codec"),
        QuickKey(id: 0xF203, label: "BT Name"),
        QuickKey(id: 0xFB02, label: "Model"),
    ]

    @State private var keyText = "FC06"
    @State private var lastRead: (key: Int, hex: String)?
    @State private var edit = ""
    @State private var useAscii = false
    @State private var relay = true
    @State private var armed = false
    @State private var typedKey = ""
    @State private var outcome: String?
    @State private var disarmTask: Task<Void, Never>?

    private var key: Int? { parseNvkeyId(keyText) }
    private var pending: Bool { snapshot.pending["nvRead"] == true || snapshot.pending["nvWrite"] == true }

    private var editBytes: Data? {
        if useAscii { return edit.data(using: .utf8) }
        let clean = edit.lowercased().replacingOccurrences(of: "^0x", with: "", options: .regularExpression)
        guard clean.count % 2 == 0, !clean.isEmpty else { return nil }
        guard clean.allSatisfy({ $0.isHexDigit }) else { return nil }
        var data = Data()
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            data.append(UInt8(clean[index..<next], radix: 16) ?? 0)
            index = next
        }
        return data
    }

    /// Identity keys must be read first, and a length change needs the key typed out.
    private var identityGate: (needsRead: Bool, needsTyped: Bool, cleared: Bool) {
        guard let key, isIdentityNvkey(key) else { return (false, false, true) }
        guard let last = lastRead, last.key == key else { return (true, false, false) }
        let readLength = last.hex.split(separator: " ").count
        let newLength = editBytes?.count ?? 0
        if readLength == newLength { return (false, false, true) }
        let want = String(key, radix: 16).uppercased()
        let got = typedKey.trimmingCharacters(in: .whitespaces).uppercased().replacingOccurrences(of: "^0X", with: "", options: .regularExpression)
        return (false, true, got == want)
    }

    var body: some View {
        List {
            Section(language.t("Quick keys")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 86)), GridItem(.adaptive(minimum: 86)),
                                    GridItem(.adaptive(minimum: 86)), GridItem(.adaptive(minimum: 86))],
                          spacing: 8) {
                    ForEach(Self.quickKeys) { quick in
                        Button {
                            keyText = String(quick.id, radix: 16).uppercased()
                            armed = false
                            Task { await read() }
                        } label: {
                            VStack(spacing: 2) {
                                Text(nvkeyHex(quick.id).replacingOccurrences(of: "0x", with: ""))
                                    .font(.system(size: 13, weight: .semibold))
                                Text(language.t(quick.label))
                                    .font(.system(size: 10))
                                    .foregroundStyle(AppColor.secondaryText)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(AppColor.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                HStack(spacing: 10) {
                    TextField(language.t("NVKEY id"), text: $keyText)
                        .font(.system(size: 15, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .onChange(of: keyText) { _, _ in armed = false }
                        .frame(maxWidth: 110)
                    Button {
                        armed = false
                        Task { await read() }
                    } label: {
                        if pending {
                            ProgressView().controlSize(.small)
                        } else {
                            Text(language.t("Read"))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(key == nil || pending)
                }

                if let key, isIdentityNvkey(key) {
                    Label(language.t("Identity key — a write here changes what iOS reads about the buds. Read before writing."),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppColor.warn)
                } else if key == 0xF204 {
                    Label(language.t("0xF204 switches the AAC codec. Off means the buds fall back to SBC."),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppColor.warn)
                }

                if let last = lastRead {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("\(nvkeyHex(last.key)) · \((last.hex.count + 1) / 3) bytes")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(AppColor.secondaryText)
                            Spacer()
                            Button {
                                UIPasteboard.general.string = last.hex
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 12))
                            }
                            .buttonStyle(.borderless)
                        }
                        HexDumpView(hex: last.hex)
                    }
                }
            }

            Section(language.t("Write")) {
                Picker(language.t("Format"), selection: $useAscii) {
                    Text(language.t("Hex")).tag(false)
                    Text(language.t("ASCII")).tag(true)
                }
                .pickerStyle(.segmented)

                TextField(useAscii ? "text" : "01 00 ff", text: $edit, axis: .vertical)
                    .font(.system(size: 14, design: .monospaced))
                    .autocorrectionDisabled()
                    .lineLimit(2...4)
                    .onChange(of: edit) { _, _ in armed = false }

                HStack {
                    Toggle(language.t("Relay to partner"), isOn: $relay)
                        .font(.system(size: 14))
                    Spacer()
                }

                if identityGate.needsRead {
                    Text(language.t("Read this identity key first — a blind write is dangerous."))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppColor.warn)
                } else if identityGate.needsTyped {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(language.format("New value length differs from the stored one. Type the key id %@ to confirm.", key.map(nvkeyHex) ?? ""))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppColor.warn)
                        TextField(language.t("Key id"), text: $typedKey)
                            .font(.system(size: 14, design: .monospaced))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.characters)
                    }
                }

                Button {
                    write()
                } label: {
                    HStack {
                        Spacer()
                        if pending { ProgressView().controlSize(.small) }
                        Text(armed
                             ? language.format("Tap again to write %@", key.map(nvkeyHex) ?? "")
                             : language.t("Write"))
                        Spacer()
                    }
                    .frame(height: 34)
                }
                .buttonStyle(.borderedProminent)
                .tint(armed ? AppColor.low : AppColor.accent)
                .disabled(key == nil || editBytes == nil || !identityGate.cleared || pending)

                if let outcome {
                    Text(outcome)
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.secondaryText)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(language.t("NVKEY Inspector"))
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { disarmTask?.cancel() }
    }

    private func read() async {
        guard let key else { return }
        outcome = nil
        if let hex = await backend.readNvkey(key) {
            lastRead = (key, hex)
            if !useAscii {
                // The read-back pre-fills the editor, matching the web inspector.
                edit = hex
            }
        }
    }

    private func write() {
        guard let key, let bytes = editBytes else { return }
        if !armed {
            armed = true
            disarmTask?.cancel()
            disarmTask = Task {
                try? await Task.sleep(nanoseconds: 3_500_000_000)
                if !Task.isCancelled { armed = false }
            }
            return
        }
        armed = false
        Task {
            let hex = bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
            if let result = await backend.writeNvkey(key, hex: hex, relay: relay) {
                outcome = result.ok
                    ? language.format("Wrote %d bytes to %@ · partner: %@", bytes.count, nvkeyHex(key), partnerLabel(result.partner))
                    : language.format("The buds rejected the write to %@.", nvkeyHex(key))
                await read()
            }
        }
    }

    private func partnerLabel(_ partner: String) -> String {
        switch partner {
        case "verified": language.t("verified")
        case "not-relayed": language.t("primary only")
        case "no-partner": language.t("no partner")
        case "mismatch": language.t("mismatch")
        case "unreadable": language.t("unreadable")
        default: language.t("relay failed")
        }
    }
}

// MARK: - Flash dumper

/// Read-only SPI flash dumper over RACE 0x0403; the result lands in a shareable file.
struct FlashDumpScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    @EnvironmentObject private var language: LanguageStore
    let snapshot: NativeSnapshot

    @State private var presetId: String?
    @State private var dumpURL: URL?
    @State private var running = false
    @State private var seconds: Int?
    @State private var failure: String?

    private var presets: [NativeSnapshot.NativeDumpPreset] { snapshot.dumpPresets ?? [] }

    private var preset: NativeSnapshot.NativeDumpPreset? {
        presets.first { $0.id == presetId } ?? presets.first
    }

    var body: some View {
        List {
            if let failure {
                Section {
                    Label(failure, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColor.warn)
                }
            }

            if let dumpURL {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(language.format("Saved %@", dumpURL.lastPathComponent), systemImage: "checkmark.circle.fill")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(AppColor.good)
                        Text(dumpURL.path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(AppColor.secondaryText)
                            .textSelection(.enabled)
                        ShareLink(item: dumpURL, preview: SharePreview(dumpURL.lastPathComponent)) {
                            Label(language.t("Share file"), systemImage: "square.and.arrow.up")
                                .font(.system(size: 15, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }

            if let progress = backend.dumpProgress, running {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: progress.fraction)
                            .tint(AppColor.accent)
                        HStack {
                            Text(language.format("Page %d of %d", progress.pagesRead ?? 0, progress.pagesTotal ?? 0))
                                .font(.system(size: 12, weight: .medium))
                                .monospacedDigit()
                            Spacer()
                            Text("\(Int(progress.fraction * 100))%")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                        }
                        .foregroundStyle(AppColor.secondaryText)
                    }
                }
            }

            Section(language.t("Read-only presets")) {
                ForEach(presets) { item in
                    Button {
                        presetId = item.id
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .frame(width: 16)
                                .opacity(preset?.id == item.id ? 1 : 0)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.label)
                                    .font(.system(size: 15, weight: preset?.id == item.id ? .semibold : .regular))
                                    .foregroundStyle(.white)
                                Text(item.description)
                                    .font(.system(size: 11))
                                    .foregroundStyle(AppColor.secondaryText)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(running)
                }
            }

            Section {
                if running {
                    Button(role: .cancel) {
                        Task {
                            await backend.abortDump()
                            running = false
                            backend.dumpProgress = nil
                        }
                    } label: {
                        Text(language.t("Cancel dump"))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        start()
                    } label: {
                        Text(language.t("Dump to file"))
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(preset == nil)

                    if let seconds {
                        Text(language.format("Finished in %ds.", seconds))
                            .font(.system(size: 12))
                            .foregroundStyle(AppColor.secondaryText)
                    }
                    Label(language.t("Read-only: the dumper sends no flash writes, ever."),
                          systemImage: "checkmark.shield.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(AppColor.good)
                }

            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(language.t("Flash Dumper"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func start() {
        guard let preset, !running else { return }
        running = true
        dumpURL = nil
        seconds = nil
        failure = nil
        let startedAt = Date()
        Task {
            defer { running = false }
            guard let data = await backend.dumpFlash(startAddr: Int(preset.startAddr), length: Int(preset.length)) else {
                backend.dumpProgress = nil
                failure = backend.lastError ?? language.t("The dump returned no data.")
                return
            }
            backend.dumpProgress = nil
            seconds = max(1, Int(Date().timeIntervalSince(startedAt)))

            let firmware = (snapshot.firmware ?? "airoha")
                .replacingOccurrences(of: "[^a-zA-Z0-9.]+", with: "-", options: .regularExpression)
            let address = String(format: "%08X", Int(preset.startAddr))
            let name = "airreps-\(firmware)-\(preset.id)-\(address).bin"
            do {
                let folder = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                         appropriateFor: nil, create: true)
                let url = folder.appendingPathComponent(name)
                try data.write(to: url, options: .atomic)
                dumpURL = url
            } catch {
                failure = language.format("Could not save the dump: %@", error.localizedDescription)
            }
        }
    }
}

// MARK: - Hex dump

/// Offset + hex + ASCII columns, like the web Lab's HexDump.
struct HexDumpView: View {
    let hex: String

    private var rows: [(offset: Int, hex: String, ascii: String)] {
        let clean = hex.split(separator: " ").joined()
        var result: [(Int, String, String)] = []
        let bytes: [UInt8] = stride(from: 0, to: clean.count, by: 2).map { index in
            let start = clean.index(clean.startIndex, offsetBy: index)
            let end = clean.index(start, offsetBy: 2)
            return UInt8(clean[start..<end], radix: 16) ?? 0
        }
        for row in stride(from: 0, to: max(bytes.count, 1), by: 16) {
            let slice = Array(bytes.dropFirst(row).prefix(16))
            let hexPart = slice.map { String(format: "%02x", $0) }.joined(separator: " ")
            let asciiPart = String(slice.map { $0 >= 32 && $0 < 127 ? Character(UnicodeScalar($0)) : "·" })
            result.append((row, hexPart, asciiPart))
        }
        return result
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(rows, id: \.offset) { row in
                    HStack(spacing: 12) {
                        Text(String(format: "%04x", row.offset))
                            .foregroundStyle(AppColor.headingText)
                        Text(row.hex)
                        Text(row.ascii)
                            .foregroundStyle(AppColor.accent)
                    }
                    .font(.system(size: 11, design: .monospaced))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 200)
    }
}
