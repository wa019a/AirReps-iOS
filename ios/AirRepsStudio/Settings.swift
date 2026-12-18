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
        "Copied": "已复制",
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
        "Backup export failed.": "备份导出失败。",
        "Backup restore failed.": "备份恢复失败。",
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
        "An EQ for your ears": "为你的耳朵定制的 EQ",
        "Studio plays quiet tones at eight pitches on each ear, then boosts the pitches you hear less well — on top of every EQ you choose.": "Studio 会在每只耳朵播放八个音高的轻柔测试音，然后在你听得较差的音高上加增益——叠加在你选的任何 EQ 之上。",
        "Find a quiet place. Noise cancellation is on during the test; your own EQ is paused.": "找一个安静的地方。测试期间会开启降噪，你自己的 EQ 会暂停。",
        "Find a quiet place. Off mode is on during the test; your own EQ is paused.": "找一个安静的地方。测试期间耳机会关闭降噪，你自己的 EQ 会暂停。",
        "Push the earbuds in so they seal well — a loose fit loses the low pitches.": "把耳机戴紧、保证密封——佩戴松动会丢失低频。",
        "Tap as soon as you hear a tone, even a faint one. Sometimes nothing plays: don't tap then.": "一听到测试音就点击，哪怕很轻。有时不会播放声音，这时请不要点击。",
        "About five minutes: right ear first, then left.": "大约五分钟：先右耳，后左耳。",
        "Not a medical test: it compares how well you hear different pitches, not how well you hear overall.": "这不是医学测试：它比较的是你听不同音高的能力，而不是整体听力。",
        "Connect the earbuds first.": "请先连接耳机。",
        "Personal Tuning needs a TigerBuilder / Airoha (YFY) connection.": "个人调音需要 TigerBuilder / Airoha (YFY) 连接。",
        "Sound goes to the earbuds": "声音正在输出到耳机",
        "Choose the earbuds as the audio output": "请选择耳机作为音频输出",
        "Volume at 50 %": "音量已在 50%",
        "Set the volume to 50 %% with the buttons (now %d%%)": "请用音量键把音量调到 50%%（当前 %d%%）",
        "Start": "开始",
        "Right ear": "右耳",
        "Left ear": "左耳",
        "Item %d of %d": "第 %d 项，共 %d 项",
        "Starting the sound …": "正在启动声音……",
        "Setting a flat EQ …": "正在设置平直 EQ……",
        "Turning on noise cancellation …": "正在开启降噪……",
        "Turning on Off mode …": "正在关闭降噪模式……",
        "Checking the volume …": "正在检查音量……",
        "Getting ready": "正在准备",
        "This takes a few seconds. The first tone follows by itself.": "需要几秒钟，第一声测试音会自动播放。",
        "I hear it": "我听到了",
        "Tap as soon as you hear the tone": "一听到测试音就点击",
        "No tone was playing. Tap only when you hear one.": "刚才没有播放测试音。请只在听到声音时点击。",
        "Tap when you hear a tone, however quiet.": "听到测试音就点击，无论多轻。",
        "Pause": "暂停",
        "Now the left ear": "现在轮到左耳",
        "Same as before, the tones now play on the left.": "和刚才一样，只是测试音改为在左耳播放。",
        "Continue": "继续",
        "The volume changed": "音量变了",
        "Set it back to 50 % with the buttons; the test continues by itself.": "请用音量键调回 50%，测试会自动继续。",
        "Noise cancellation is off": "降噪已关闭",
        "Off mode is not active": "未启用关闭模式",
        "The test needs Off mode to stay consistent. Switch it on here or on the earbuds; the test continues by itself.": "测试需要保持关闭模式一致。请在这里或耳机上开启关闭模式；测试会自动继续。",
        "Turn On Off Mode": "开启关闭模式",
        "Quiet tones drown in the surroundings without it. Turn it on here or on the earbuds; the test continues by itself.": "不开降噪的话，轻柔的测试音会被环境声盖住。在这里或耳机上开启即可，测试会自动继续。",
        "Turn On Noise Cancellation": "开启降噪",
        "The sound is not going to the earbuds": "声音没有输出到耳机",
        "Choose the earbuds as the audio output again.": "请重新选择耳机作为音频输出。",
        "Paused": "已暂停",
        "Continue when it is quiet around you.": "等周围安静下来后继续。",
        "Your personal tuning": "你的个人调音",
        "You hear all pitches about equally well, so there is little to adjust. Raise the strength to hear a difference.": "你听各个音高的能力差不多，没有什么需要调整的。可以调高强度来听出区别。",
        "Boosts the pitches you heard less well through these earbuds, on top of the EQ that plays. Listen while you move the slider.": "在这副耳机上，把你听得较差的音高增益一些，叠加在当前播放的 EQ 之上。拖动滑块时可以直接试听。",
        "On (switch off to compare)": "开启（可关闭对比）",
        "Strength": "强度",
        "Strength %d%%": "强度 %d%%",
        "20 % is the starting point: a fixed EQ also lifts loud sounds, so it compensates less than a hearing aid.": "20% 只是起点：固定 EQ 也会放大响亮的声音，所以补偿量比助听器保守。",
        "Your left ear needs about %d dB more. Your tuning is the same for both ears, so move the balance a little to the left (Settings › Accessibility › Audio & Visual › Balance).": "你的左耳大约需要多 %d dB。调音对两只耳朵相同，可以把平衡稍微调向左边（设置 › 辅助功能 › 音频与视觉 › 平衡）。",
        "Your right ear needs about %d dB more. Your tuning is the same for both ears, so move the balance a little to the right (Settings › Accessibility › Audio & Visual › Balance).": "你的右耳大约需要多 %d dB。调音对两只耳朵相同，可以把平衡稍微调向右边（设置 › 辅助功能 › 音频与视觉 › 平衡）。",
        "Not heard even at the loudest tone: %@. The boost there is at most 6 dB. If this surprises you, have your hearing checked.": "即使用最大的音量也听不到：%@。这些频点的增益最多 6 dB。如果这出乎你的意料，建议检查一下听力。",
        "The low pitches (250–500 Hz) came out about %d dB weaker. With earbuds that is usually the fit or noise under the seal, not your hearing, so the boost there stays at most 3 dB. A deeper fit or other ear tips can help.": "低频（250–500 Hz）的结果大约弱了 %d dB。对入耳式耳机来说，这通常取决于佩戴密封或其下的噪声，而不是听力，所以这里的增益最多 3 dB。戴得更深或换耳帽可能有帮助。",
        "Some answers did not fit together (the repeated 1 kHz tone, or taps while nothing played). The result may be inaccurate: retake the test in a quiet place.": "有些回答前后不一致（重复的 1 kHz 测试音，或没有声音时也点击了）。结果可能不准确：请在安静的地方重测。",
        "Plays on top of every EQ while Studio is connected. Saved flash slots and shared preset codes keep the plain curve — the tuning is never baked into them.": "在 Studio 连接期间叠加在每个 EQ 之上。保存到耳机的闪存槽位和分享代码始终是原始曲线——个人调音不会写入其中。",
        "Discard": "放弃",
        "Keep": "保留",
        "Remove": "删除",
        "Retake Test": "重新测试",
        "Done": "完成",
        "Personal Tuning": "个人调音",
        "Use Off mode during hearing test": "听力测试时使用关闭模式",
        "Instead of Noise Cancellation": "不使用降噪模式",
        "Hearing Test …": "听力测试……",
        "Retake Test …": "重新测试……",
        "A short test finds the pitches you hear less well and boosts them on top of this EQ.": "做一个简短的测试，找出你听得较差的音高，并在这条 EQ 之上补足它们。",
        "Boosts the pitches the test found you hear less well, on top of this curve.": "把测试发现你听得较差的音高，叠加在这条曲线之上。",
        // Bridge connection errors arrive from the web transport in English; the banner translates them.
        "BLE GATT connection timed out after %d s while waiting for the browser to connect (before Airoha service discovery). %@": "蓝牙 GATT 连接超时（%d 秒），浏览器未能连接（在进行 Airoha 服务发现之前）。%@",
        "Put the earbuds in pairing mode (both buds in the case, lid open) or disconnect them in this device’s Bluetooth settings, then retry.": "请把耳机置于配对模式（两只耳机都放入充电盒、盒盖打开），或在此设备的蓝牙设置中断开耳机，然后重试。",
        "Dismiss error": "关闭提示",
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
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        result = nil
                        export()
                    } label: {
                        Label(language.t("Export settings backup"), systemImage: "square.and.arrow.up")
                            .font(.system(size: 15))
                    }
                    .buttonStyle(BackupActionButtonStyle())
                    .disabled(working)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        result = nil
                        importing = true
                    } label: {
                        Label(language.t("Restore from backup…"), systemImage: "square.and.arrow.down")
                            .font(.system(size: 15))
                    }
                    .buttonStyle(BackupActionButtonStyle())
                    .disabled(working)
                    .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }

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
            guard let json = await backend.exportSettingsBackup() else {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                result = "Backup export failed."
                return
            }
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmm"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("airreps-backup-\(formatter.string(from: Date())).json")
            try? json.data(using: .utf8)?.write(to: url)
            exportURL = url
            result = "Backup captured. Use Share to save or send it."
            UINotificationFeedbackGenerator().notificationOccurred(.success)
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
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else {
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                self.result = "Backup restore failed."
            }
        }
    }
}

private struct BackupActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(maxWidth: .infinity, minHeight: 44)
            .padding(.horizontal, 16)
            .background(configuration.isPressed ? AppColor.accent.opacity(0.16) : Color.clear)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
