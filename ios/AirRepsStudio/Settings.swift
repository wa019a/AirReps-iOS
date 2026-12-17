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
    static var current: AppLanguage {
        let raw = UserDefaults.standard.string(forKey: "app.language") ?? "en"
        return AppLanguage(rawValue: raw) ?? .english
    }

    static func t(_ english: String, language: AppLanguage) -> String {
        guard language == .chinese, let zh = zhTable[english] else { return english }
        return zh
    }

    static let zhTable: [String: String] = [
        // Tabs, connect flow, device status, controls, tools and backup.
        // Brand and chipset names stay in English; technical terms keep their usual form.
        "Controls": "控制",
        "EQ": "均衡器",
        "Identity": "身份",
        "Advanced": "高级",
        "Compatible models": "兼容机型",
        "Starting Studio…": "正在启动 Studio…",
        "AirReps Studio": "AirReps Studio",
        "Tune your earbuds over Bluetooth LE: battery, noise control, EQ presets and live packet logs.": "通过蓝牙 LE 调校耳机：电量、降噪、均衡器预设和实时数据包日志。",
        "Connect earbuds": "连接耳机",
        "Show all devices": "显示全部设备",
        "Searching…": "搜索中…",
        "Only read and settings commands are sent — firmware and flash memory stay untouched.": "只发送读取和设置指令，不改动固件和闪存。",
        "Your earbuds stay connected for audio; Studio uses an extra control channel.": "耳机照常用于音频播放，Studio 只额外使用一条控制通道。",
        "Choose a device": "选择设备",
        "Studio command failed": "Studio 命令失败",
        "Connected": "已连接",
        "Find My Buds": "查找耳机",
        "Ring left bud": "左耳响铃",
        "Ring both buds": "双耳响铃",
        "Ring right bud": "右耳响铃",
        "Ringing…": "响铃中…",
        "Stop ringing": "停止响铃",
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
        "SDK": "SDK",
        "Transport": "传输方式",
        "Bluetooth LE": "蓝牙 LE",
        "USB serial": "USB 串口",
        "Mac bridge": "Mac 网桥",
        "Demo": "演示",
        "Headset": "头戴式耳机",
        "Earbuds": "耳机",
        "Case": "充电盒",
        "Unknown": "未知",
        "AirReps earbuds": "AirReps 耳机",
        "Listening Mode": "聆听模式",
        "Off": "关闭",
        "Transparency": "通透模式",
        "Noise Cancellation": "降噪",
        "Adaptive": "自适应",
        "Applying…": "应用中…",
        "Equalizer": "均衡器",
        "Presets": "预设",
        "Copy share code": "复制分享码",
        "Import code…": "导入代码…",
        "Slot": "槽位",
        "Slot %d": "槽位 %d",
        "Saved to buds": "已写入耳机",
        "Save to buds": "写入耳机",
        "Writes the curve to flash NVKEY slot %d on both buds and activates it — it survives reboots.": "将曲线写入两只耳机的闪存 NVKEY 槽位 %d 并立即启用，重启后仍保留。",
        "32 Hz → 16 kHz · ±12 dB · applied live while you drag": "32 Hz 至 16 kHz · ±12 dB · 拖动时实时生效",
        "Import EQ code": "导入 EQ 代码",
        "Import": "导入",
        "Paste an AIRREPS-EQ1: code or AutoEQ / EqualizerAPO filters.": "粘贴 AIRREPS-EQ1: 代码，或 AutoEQ / EqualizerAPO 滤波参数。",
        "Cancel": "取消",
        "Features": "功能",
        "ANC Scene": "ANC 场景",
        "ANC filter": "ANC 滤波",
        "Gestures & Timing": "手势与时长",
        "Sensitivity": "灵敏度",
        "No controls are writable on this chipset.": "该芯片没有可写的控制项。",
        "Show popup": "显示弹窗",
        "Adaptive ANC": "自适应降噪",
        "Vivid transparency": "鲜明通透",
        "Wind noise reduction": "风噪抑制",
        "Conversation awareness": "对话感知",
        "In-ear detection": "入耳检测",
        "Case chime": "充电盒提示音",
        "Hey Siri": "Hey Siri",
        "Game mode": "游戏模式",
        "Touch only when worn": "仅在佩戴时触控",
        "Head gestures": "头部手势",
        "Default": "默认",
        "Slow": "慢",
        "Slowest": "最慢",
        "Shorter": "较短",
        "Shortest": "最短",
        "Low": "低",
        "Medium": "中",
        "High": "高",
        "Fixed": "固定",
        "Head Tracked": "头部追踪",
        "Head Tracking": "头部追踪",
        "Press Speed": "按压速度",
        "Press & Hold Duration": "按压时长",
        "Wind Sensitivity": "风噪灵敏度",
        "Press Sensitivity · Left": "按压灵敏度 · 左",
        "Press Sensitivity · Right": "按压灵敏度 · 右",
        "In-Ear Sensitivity · Left": "入耳灵敏度 · 左",
        "In-Ear Sensitivity · Right": "入耳灵敏度 · 右",
        "Instructions:": "操作说明：",
        "1. Place earbuds in the case, keep the case lid open and wait for the case light to turn off.": "1. 将耳机放入充电盒，保持盒盖打开，等待指示灯熄灭。",
        "2. Flycc enables/disables the case sound control button.": "2. Flycc 用于开启或关闭充电盒的声音控制按钮。",
        "3. Pull out earbuds while keeping the case lid open, wait for more than 2 seconds to re-enter the case, and wait for the case light to turn off before the setting takes effect.": "3. 保持盒盖打开取出耳机，等待 2 秒以上再放回，等指示灯熄灭后设置才会生效。",
        "Deep": "深度",
        "Balanced": "均衡",
        "Mild": "轻度",
        "Indoor": "室内",
        "Outdoor": "室外",
        "Bluetooth Name": "蓝牙名称",
        "Case Serial": "充电盒序列号",
        "Left Serial": "左耳序列号",
        "Right Serial": "右耳序列号",
        "Not set": "未设置",
        "Connect your earbuds in Studio to see identity details.": "在 Studio 中连接耳机后即可查看身份信息。",
        "Edit": "编辑",
        "New name": "新名称",
        "New serial": "新序列号",
        "Save": "保存",
        "1–32 UTF-8 bytes. Verified by read-back after writing.": "1–32 个 UTF-8 字节，写入后会回读校验。",
        "Printable ASCII only. Verified by read-back after writing.": "仅支持可打印 ASCII 字符，写入后会回读校验。",
        "The buds report different names — edit the name to repair both copies.": "两只耳机上报的名称不一致，修改名称即可修复。",
        "Writes are verified by reading the value back from the buds. The iPhone picks up the new name after reconnecting.": "写入后会从耳机回读校验，重新连接后 iPhone 才会显示新名称。",
        "Tools": "工具",
        "NVKEY Inspector": "NVKEY 检查器",
        "Flash Dumper (read-only)": "闪存转储（只读）",
        "Flash Dumper": "闪存转储",
        "Packets": "数据包",
        "Clear": "清除",
        "No packets yet — connect your earbuds to see RACE traffic.": "还没有数据包，连接耳机后即可查看 RACE 流量。",
        "The Lab tools wake up with the Studio backend.": "实验室工具会随 Studio 后端一起启动。",
        "The Lab tools need a TigerBuilder / Airoha (YFY) connection.": "实验室工具需要 TigerBuilder / Airoha (YFY) 连接。",
        "Backup": "备份与恢复",
        "Export settings backup": "导出设置备份",
        "Restore from backup…": "从备份恢复…",
        "Export a JSON backup of the earbuds' settings, custom EQ slots and DSP tuning. Restore writes the values back and verifies each one.": "将耳机设置、自定义 EQ 槽位和 DSP 调校导出为 JSON 备份；恢复时会写回并逐项校验。",
        "Settings backup works on TigerBuilder / Airoha (YFY) connections.": "设置备份仅支持 TigerBuilder / Airoha (YFY) 连接。",
        "Talking to the buds…": "正在与耳机通信…",
        "Backup captured. Use Share to save or send it.": "备份已生成，可通过分享保存或发送。",
        "Could not read the backup file.": "无法读取备份文件。",
        "Restored": "已恢复",
        "Unchanged": "未变化",
        "Skipped": "已跳过",
        "Share %@": "分享 %@",
        "AB156x / AB157x — full control": "AB156x / AB157x，完整控制",
        "StarFun chips — noise control & EQ": "StarFun 芯片，支持降噪与 EQ",
        "BullSuper chips — battery & ANC": "BullSuper 芯片，支持电量与降噪",
        "supported": "已支持",
        "Loading models…": "正在加载机型…",
        "Quick keys": "快捷键值",
        "Serial": "序列号",
        "FW Version": "固件版本",
        "AAC Codec": "AAC 编解码器",
        "BT Name": "蓝牙名称",
        "Read": "读取",
        "Write": "写入",
        "Format": "格式",
        "Hex": "十六进制",
        "ASCII": "ASCII",
        "NVKEY id": "NVKEY ID",
        "Key id": "键值 ID",
        "Relay to partner": "同步到另一只耳机",
        "Identity key — a write here changes what iOS reads about the buds. Read before writing.": "身份键值，写入会改变 iOS 读取到的耳机信息，请先读取再写入。",
        "0xF204 switches the AAC codec. Off means the buds fall back to SBC.": "0xF204 用于切换 AAC 编解码器，关闭后耳机会回退到 SBC。",
        "Read this identity key first — a blind write is dangerous.": "请先读取该身份键值，直接写入有风险。",
        "New value length differs from the stored one. Type the key id %@ to confirm.": "新值长度与原值不同，请输入键值 ID %@ 确认。",
        "Tap again to write %@": "再次点击以写入 %@",
        "Wrote %d bytes to %@ · partner: %@": "已向 %@ 写入 %d 字节，另一只耳机：%@",
        "The buds rejected the write to %@.": "耳机拒绝写入 %@。",
        "verified": "已校验",
        "primary only": "仅主耳",
        "no partner": "无另一只耳机",
        "mismatch": "不一致",
        "unreadable": "无法读取",
        "relay failed": "同步失败",
        "Page %d of %d": "第 %d 页，共 %d 页",
        "Read-only presets": "只读预设",
        "Cancel dump": "取消转储",
        "Dump to file": "转储到文件",
        "Finished in %ds.": "用时 %d 秒。",
        "Read-only: the dumper sends no flash writes, ever.": "只读：转储过程不会向闪存写入任何数据。",
        "Connect your earbuds in Studio to edit EQ.": "在 Studio 中连接耳机后即可编辑均衡器。",
        "This earbud model has no parametric EQ editor. Use the EQ presets on the Controls tab.": "该耳机型号没有参数均衡器，可在控制标签页使用 EQ 预设。",
        "Firmware version": "固件版本",
        "Firmware updates are only available in the web app for now. The iOS app does not write firmware.": "固件升级目前仅支持网页版，iOS 版不会写入固件。",
        "Connect your earbuds in Studio to see firmware details.": "在 Studio 中连接耳机后即可查看固件信息。",
    ]
}

@MainActor
final class LanguageStore: ObservableObject {
    @Published var language: AppLanguage {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: "app.language") }
    }

    init() {
        language = L10n.current
    }

    func t(_ english: String) -> String {
        L10n.t(english, language: language)
    }

    func format(_ pattern: String, _ arguments: CVarArg...) -> String {
        String(format: L10n.t(pattern, language: language), arguments: arguments)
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
    @EnvironmentObject private var language: LanguageStore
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
                        Section(language.t(group.title)) {
                            Text(language.t(group.blurb))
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
                                        Text(language.t("Connected"))
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(AppColor.good)
                                    } else if model.status != "supported" {
                                        Text(language.t(model.status))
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
                    HStack { ProgressView(); Text(language.t("Loading models…")) }
                        .foregroundStyle(AppColor.secondaryText)
                }
            }
            .navigationTitle(language.t("Compatible models"))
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
    @EnvironmentObject private var language: LanguageStore
    let snapshot: NativeSnapshot

    @State private var exportURL: URL?
    @State private var importing = false
    @State private var result: String?
    @State private var working = false

    private var isYfy: Bool { snapshot.chipset == "yfy" }

    var body: some View {
        List {
            Section {
                Text(language.t("Export a JSON backup of the earbuds' settings, custom EQ slots and DSP tuning. Restore writes the values back and verifies each one."))
                    .font(.system(size: 13))
                    .foregroundStyle(AppColor.secondaryText)
            }

            if !isYfy {
                Section {
                    Label(language.t("Settings backup works on TigerBuilder / Airoha (YFY) connections."),
                          systemImage: "info.circle")
                        .font(.system(size: 13))
                        .foregroundStyle(AppColor.secondaryText)
                }
            } else {
                Section {
                    if working {
                        HStack { ProgressView(); Text(language.t("Talking to the buds…")) }
                            .foregroundStyle(AppColor.secondaryText)
                    }
                    Button {
                        export()
                    } label: {
                        Label(language.t("Export settings backup"), systemImage: "square.and.arrow.up")
                            .font(.system(size: 15))
                    }
                    .disabled(working)

                    Button {
                        importing = true
                    } label: {
                        Label(language.t("Restore from backup…"), systemImage: "square.and.arrow.down")
                            .font(.system(size: 15))
                    }
                    .disabled(working)

                    if let result {
                        Text(language.t(result))
                            .font(.system(size: 12))
                            .foregroundStyle(AppColor.secondaryText)
                    }
                }

                if let exportURL {
                    Section {
                        ShareLink(item: exportURL, preview: SharePreview(exportURL.lastPathComponent)) {
                            Label(language.format("Share %@", exportURL.lastPathComponent), systemImage: "square.and.arrow.up.fill")
                                .font(.system(size: 15))
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(language.t("Backup"))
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
                self.result = "\(language.t("Restored")) \(outcome.restored) · \(language.t("Unchanged")) \(outcome.unchanged) · \(language.t("Skipped")) \(outcome.skipped)"
            }
        }
    }
}
