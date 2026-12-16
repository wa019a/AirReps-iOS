import SwiftUI
import UniformTypeIdentifiers

// MARK: - Language

enum AppLanguage: String, CaseIterable, Identifiable {
    case english = "en"
    case chinese = "zh"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .english: "English"
        case .chinese: "中文"
        }
    }
}

/// Tiny L10n layer for the native chrome. The web backend keeps its own i18n;
/// these strings only cover the SwiftUI shell. Missing keys fall back to English.
enum L10n {
    static func t(_ english: String, language: AppLanguage) -> String {
        guard language == .chinese, let zh = zhTable[english] else { return english }
        return zh
    }

    static let zhTable: [String: String] = [
        // Tabs & shell
        "Studio": "工作室",
        "Identity": "身份",
        "Lab": "高级实验室",
        "Compatible models": "兼容机型",
        "Starting Studio…": "正在启动 Studio…",

        // Connect
        "AirReps Studio": "AirReps Studio",
        "Tune your earbuds over Bluetooth LE: battery, noise control, EQ presets and live packet logs.":
            "通过蓝牙 LE 调校你的耳机：电量、降噪、均衡器和实时数据包日志。",
        "Connect earbuds": "连接耳机",
        "Show all devices": "显示全部设备",
        "Searching…": "搜索中…",
        "Only read and settings commands are sent — firmware and flash memory stay untouched.":
            "只发送读取和设置指令——固件与闪存不会被改动。",
        "Your earbuds stay connected for audio; Studio uses an extra control channel.":
            "耳机照常用于音频；Studio 只是额外占用一条控制通道。",

        // Status & device
        "Connected": "已连接",
        "Battery": "电量",
        "Find My Buds": "查找耳机",
        "Ring left bud": "响铃左耳",
        "Ring both buds": "双耳齐响",
        "Ring right bud": "响铃右耳",
        "Ringing…": "响铃中…",
        "Stop ringing": "停止发声",
        "Refresh battery": "刷新电量",
        "Disconnect": "断开连接",
        "Device": "设备",
        "About": "关于",
        "Settings": "设置",
        "Controls & Gestures": "控制与手势",
        "Equalizer Studio": "均衡器工作室",
        "Not reported": "未上报",
        "Model": "型号",
        "Chipset": "芯片",
        "Firmware": "固件",
        "Transport": "传输方式",
        "Bluetooth LE": "蓝牙 LE",
        "USB serial": "USB 串口",
        "Mac bridge": "Mac 网桥",
        "Demo": "演示",

        // Listening modes
        "Listening Mode": "聆听模式",
        "Off": "关闭",
        "Adaptive": "自适应",
        "Applying…": "应用中…",

        // Lab
        "Tools": "工具",
        "NVKEY Inspector": "NVKEY 检查器",
        "Flash Dumper (read-only)": "闪存转储（只读）",
        "Packets": "数据包",
        "No packets yet — connect your earbuds to see RACE traffic.":
            "还没有数据包——连接耳机后即可看到 RACE 流量。",

        // Backup
        "Backup": "备份与恢复",
        "Export settings backup": "导出设置备份",
        "Restore from backup…": "从备份恢复…",
        "Export a JSON backup of the earbuds' settings, custom EQ slots and DSP tuning.":
            "把耳机的设置、自定义 EQ 槽位和 DSP 调校导出为 JSON 备份。",
        "Restore writes the values back to the buds and verifies each one.":
            "恢复会把数值写回耳机并逐项校验。",
    ]
}

@MainActor
final class LanguageStore: ObservableObject {
    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "app.language") }
    }

    init() {
        let raw = UserDefaults.standard.string(forKey: "app.language") ?? "en"
        language = AppLanguage(rawValue: raw) ?? .english
    }

    func t(_ english: String) -> String {
        L10n.t(english, language: language)
    }
}

/// Toolbar menu: switches the native UI language.
struct LanguageMenu: View {
    @EnvironmentObject private var language: LanguageStore

    var body: some View {
        Menu {
            ForEach(AppLanguage.allCases) { option in
                Button {
                    language.language = option
                } label: {
                    if language.language == option {
                        Label(option.label, systemImage: "checkmark")
                    } else {
                        Text(option.label)
                    }
                }
            }
        } label: {
            Image(systemName: "globe")
                .font(.system(size: 15, weight: .medium))
        }
    }
}

// MARK: - Models sheet

struct NativeModel: Decodable, Identifiable {
    let id: String
    let name: String
    let category: String
    let chipset: String
    let chipLabel: String
    let status: String
}

/// The web's compatible-models drawer: the supported catalog, grouped by chipset.
struct ModelsSheet: View {
    @EnvironmentObject private var backend: StudioBackend
    let currentModel: String?

    @State private var models: [NativeModel]?
    @State private var error: String?

    private struct Group: Identifiable {
        let id: String
        let title: String
        let blurb: String
    }

    private static let groups: [Group] = [
        Group(id: "airoha-yfy", title: "TigerBuilder / Airoha", blurb: "AB156x / AB157x — full control"),
        Group(id: "huilian", title: "Huilian (StarFun)", blurb: "StarFun chips — noise control & EQ"),
        Group(id: "airoha-hr", title: "HR (BullSuper)", blurb: "BullSuper chips — battery & ANC"),
    ]

    var body: some View {
        NavigationStack {
            List {
                if let models {
                    ForEach(Self.groups) { group in
                        Section(group.title) {
                            Text(group.blurb)
                                .font(.system(size: 12))
                                .foregroundStyle(AppColor.secondaryText)
                            ForEach(models.filter { $0.chipset == group.id }) { model in
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(model.name)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(.white)
                                        Text(model.chipLabel)
                                            .font(.system(size: 11))
                                            .foregroundStyle(AppColor.secondaryText)
                                    }
                                    Spacer()
                                    if currentModel == model.name {
                                        Text("Connected")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(AppColor.good)
                                    } else if model.status != "supported" {
                                        Text(model.status)
                                            .font(.system(size: 11))
                                            .foregroundStyle(AppColor.warn)
                                    }
                                }
                            }
                        }
                    }
                } else if let error {
                    Text(error)
                        .foregroundStyle(AppColor.secondaryText)
                } else {
                    HStack { ProgressView(); Text("Loading models…") }
                        .foregroundStyle(AppColor.secondaryText)
                }
            }
            .navigationTitle("Compatible models")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
        .task {
            do {
                let value = try await backend.getModelsRaw()
                models = value
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

// MARK: - Settings backup

/// Export/restore of the web Studio's settings backup (YFY connections).
struct BackupScreen: View {
    @EnvironmentObject private var backend: StudioBackend
    let snapshot: NativeSnapshot

    @State private var exportURL: URL?
    @State private var importing = false
    @State private var result: String?
    @State private var working = false

    private var isYfy: Bool { snapshot.chipset == "yfy" }

    var body: some View {
        List {
            Section {
                Text("Export a JSON backup of the earbuds' settings, custom EQ slots and DSP tuning. Restore writes the values back and verifies each one.")
                    .font(.system(size: 13))
                    .foregroundStyle(AppColor.secondaryText)
            }

            if !isYfy {
                Section {
                    Label("Settings backup works on TigerBuilder / Airoha (YFY) connections.",
                          systemImage: "info.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColor.secondaryText)
                }
            } else {
                Section {
                    if working {
                        HStack { ProgressView(); Text("Talking to the buds…") }
                            .foregroundStyle(AppColor.secondaryText)
                    }
                    Button {
                        export()
                    } label: {
                        Label("Export settings backup", systemImage: "square.and.arrow.up")
                            .font(.system(size: 15))
                    }
                    .disabled(working)

                    Button {
                        importing = true
                    } label: {
                        Label("Restore from backup…", systemImage: "square.and.arrow.down")
                            .font(.system(size: 15))
                    }
                    .disabled(working)

                    if let result {
                        Text(result)
                            .font(.system(size: 12))
                            .foregroundStyle(AppColor.secondaryText)
                    }
                }

                if let exportURL {
                    Section {
                        ShareLink(item: exportURL, preview: SharePreview(exportURL.lastPathComponent)) {
                            Label("Share \(exportURL.lastPathComponent)", systemImage: "square.and.arrow.up.fill")
                                .font(.system(size: 15))
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            handleImport(result)
        }
    }

    private func export() {
        working = true
        Task {
            defer { working = false }
            guard let json = await backend.exportSettingsBackup() else { return }
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmm"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("airreps-backup-\(formatter.string(from: Date())).json")
            try? json.data(using: .utf8)?.write(to: url)
            exportURL = url
            result = "Backup captured. Use Share to save or send it."
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let secured = url.startAccessingSecurityScopedResource()
        defer { if secured { url.stopAccessingSecurityScopedResource() } }
        guard let json = try? String(contentsOf: url, encoding: .utf8) else {
            self.result = "Could not read the backup file."
            return
        }
        working = true
        Task {
            defer { working = false }
            if let outcome = await backend.restoreSettingsBackup(json) {
                self.result = "Restored \(outcome.restored) · Unchanged \(outcome.unchanged) · Skipped \(outcome.skipped)"
            }
        }
    }
}
