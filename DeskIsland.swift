// 浮岛 Islet v2.4
// 设计方向：侧边玻璃栏 —— 双排贴边竖栏 + 深色透明玻璃 + 带字功能按钮 + 弹出小面板
// 自动隐藏：启动即收起只露细条；收起时只有鼠标贴到极边缘（≤2pt）停留 0.25 秒才唤起，
// 展开后离开保活区 4 秒收回，点击栏外立即强制收回，不挡桌面文件
// 功能：城市温度天气 + 最多 14 个应用（前 2 智能位，未排满时按实际行数在两条白线间全高均布）
// + 专注（完整移植「呼吸」白色顶部专注条，含预设与统计）+ 呼吸（全屏沉浸 + 声音）+ 播客 + 系统手记 + 整理（隐藏/显示桌面文件）+ 设置
// + 按天倒计时（可选：添加项目后显示在竖栏最底部，未添加不显示不占高）
// + 久坐提醒与 23 点睡觉提醒（默认开启，独立于专注，后台监测活动）
// 界面中英双语：默认跟随系统语言，菜单栏可手动切换中文 / English
// SwiftUI + AppKit 原生实现，竖栏贴在桌面壁纸层边缘，不抢窗口焦点，
// 用 visibleFrame 避开菜单栏与程序坞。

import SwiftUI
import AppKit
import CoreLocation
import ServiceManagement
import UniformTypeIdentifiers
import Combine
import QuartzCore
import UserNotifications
import AVFoundation
import CoreServices

// MARK: - 设计令牌（侧边玻璃栏）

enum Design {
    /// 双排竖栏宽度（固定，悬停绝不改窗口尺寸）/ 收起时露出的细条宽度 / 弹出小面板尺寸
    static let railWidth: CGFloat = 116
    static let collapsedVisibleWidth: CGFloat = 10
    static let popoverSize = NSSize(width: 320, height: 460)
    /// 应用位总数：双列 × 7 行，前 2 个为智能位，其余 12 个手动添加
    static let appSlotCount = 14
    static let smartSlotCount = 2
    // 竖栏高度算式（v1.5 确定性布局，逐段固定高度相加，无 Spacer、无自适应收缩）：
    //   顶部内边距        15
    //   天气区            34
    //   天气与第一条白线间距 11
    //   第一条白线         1
    //   两线之间应用网格  308（固定全高；行数按已填充应用数动态计算，见 RailView）
    //   第二条白线         1
    //   第二条白线与功能区间距 11
    //   功能区           168  = 2 列 × 3 行（专注/呼吸/播客/手记/整理/设置）
    //   [倒计时区         64  = 间距 11 + 发丝线 1 + 内容 52，仅添加倒计时后出现]
    //   底部内边距        14
    //   合计 = 15+34+11+1+308+1+11+168+14 = 563（无倒计时竖栏理想高）
    //   有倒计时时 = 563+64 = 627；未添加时该区域完全不显示、不预留高度，
    //   应用网格均布（308 全高）不受影响
    // 网格紧贴两条白线（线与网格之间零内边距）。未排满 14 个时只按
    // 已填充数排版：行数 = ceil(填充数/2)，槽高 = 308/行数，这些行
    // 铺满两线之间全高——第一行中心距第一条白线、最后一行中心距第二条
    // 白线均为槽高/2，相邻行中心距处处 = 槽高，数学上严格均布。
    // 例：10 个 = 5 行 × 槽高 61.6；14 个 = 7 行 × 槽高 44。
    static let railTopPadding: CGFloat = 15
    static let weatherHeight: CGFloat = 34
    /// 天气区与第一条白线之间、第二条白线与功能区之间的间距（只加在线的外侧）
    static let hairlineOuterGap: CGFloat = 11
    static let hairlineHeight: CGFloat = 1
    static let functionAreaHeight: CGFloat = 168
    /// 倒计时区内容高（大号天数 + 项目名小字，垂直居中）
    static let countdownContentHeight: CGFloat = 52
    /// 有倒计时时竖栏额外增加的高度 = 功能区间距 11 + 发丝线 1 + 内容 52 = 64
    static var countdownExtraHeight: CGFloat {
        hairlineOuterGap + hairlineHeight + countdownContentHeight
    }
    static let railBottomPadding: CGFloat = 14
    /// 应用最多行数（双列 × 7 行 = 14 位）；实际行数按已填充数动态计算
    static let appMaxRowCount = 7
    /// 两条白线之间区域的理想高度固定 308（排满时 7 行 × 槽高 44），
    /// 网格 frame 高度严格等于它，未排满时行距拉开铺满全高
    static let appGridIdealHeight: CGFloat = 308
    /// 除应用网格外的固定高度 = 15+34+11+1+1+11+168+14 = 255；
    /// 有倒计时时再加倒计时区 64（间距 11 + 发丝线 1 + 内容 52）= 319
    static func railFixedHeight(hasCountdown: Bool) -> CGFloat {
        railTopPadding + weatherHeight
            + hairlineOuterGap + hairlineHeight
            + hairlineHeight + hairlineOuterGap
            + functionAreaHeight
            + (hasCountdown ? countdownExtraHeight : 0)
            + railBottomPadding
    }
    /// 竖栏理想高度（无倒计时 563 / 有倒计时 627；屏幕较矮时由
    /// AppDelegate 压缩，网格行距/图标自适应，倒计时区高度不变）
    static func railIdealHeight(hasCountdown: Bool) -> CGFloat {
        railFixedHeight(hasCountdown: hasCountdown) + appGridIdealHeight
    }
    /// 深色玻璃上的强调色：播客玫瑰、专注/呼吸/手记青（比浅色版更亮）
    static let rose = Color(red: 0.95, green: 0.55, blue: 0.65)
    static let teal = Color(red: 0.35, green: 0.85, blue: 0.75)
}

/// 竖栏贴边方向
enum RailSide: String {
    case left
    case right
}

/// 弹出小面板类型
enum PopoverKind {
    case breathing
    case podcast
}

// MARK: - 本地化（中英双语，默认跟随系统）

/// 语言偏好：跟随系统 / 中文 / English，菜单栏可切换并持久化
enum LanguagePreference: String, CaseIterable {
    case system
    case zh
    case en
}

/// 语言模型：全部 UI 文案经 t(_:_:) 取词，切换时 @Published 驱动所有视图即时刷新
final class L10n: ObservableObject {
    static let shared = L10n()

    @Published var preference: LanguagePreference = .system {
        didSet { UserDefaults.standard.set(preference.rawValue, forKey: preferenceKey) }
    }

    private let preferenceKey = "deskIsland.language"

    private init() {
        if let raw = UserDefaults.standard.string(forKey: preferenceKey),
           let saved = LanguagePreference(rawValue: raw) {
            preference = saved
        }
    }

    /// 当前是否中文：手动选择优先；跟随系统时看系统首选语言是否 zh 开头
    var isChinese: Bool {
        switch preference {
        case .zh: return true
        case .en: return false
        case .system:
            return Locale.preferredLanguages.first?.hasPrefix("zh") ?? false
        }
    }

    /// 双语取词：t("专注", "Focus")
    func t(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }

    /// 已知系统应用名的双语显示（其余应用名原样显示）
    func appDisplayName(_ name: String) -> String {
        let pairs: [(String, String)] = [
            ("邮件", "Mail"), ("日历", "Calendar"), ("备忘录", "Notes"),
            ("音乐", "Music"), ("访达", "Finder"), ("手记", "Journal"),
            ("天气", "Weather"), ("播客", "Podcasts"), ("豆包", "Doubao"),
            ("系统设置", "System Settings"), ("照片", "Photos"),
            ("信息", "Messages"), ("地图", "Maps"), ("提醒事项", "Reminders"),
        ]
        for (zh, en) in pairs {
            if name == zh { return t(zh, en) }
            if name == en { return t(zh, en) }
        }
        return name
    }
}


// MARK: - 本地状态盒（替代 @State，兼容新版 Swift 编译器 + 旧系统目标）

final class BoolState: ObservableObject {
    @Published var value = false
    /// 值不变不发布：onHover 在边界反复触发时不驱动重绘（防低频闪烁）
    func set(_ newValue: Bool) {
        if value != newValue { value = newValue }
    }
}

final class IntState: ObservableObject {
    @Published var value = 0
    func set(_ newValue: Int) {
        if value != newValue { value = newValue }
    }
}

/// 小字距大写分区标签
struct Eyebrow: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(2.2)
            .foregroundStyle(color)
    }
}

/// 发丝线分区（深色玻璃上用白色低不透明度）
struct Hairline: View {
    var width: CGFloat? = nil
    var body: some View {
        Rectangle()
            .fill(Color.white.opacity(0.14))
            .frame(width: width, height: 1)
    }
}

/// 按下缩小
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7),
                       value: configuration.isPressed)
    }
}

// MARK: - 数据模型

struct AppItem: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var path: String
}

final class Store: ObservableObject {
    static let shared = Store()

    /// 用户手动添加的应用（保持用户顺序），持久化
    @Published var items: [AppItem] = [] {
        didSet { save() }
    }
    /// 智能位应用（前 2 位）：按使用情况自动选出，启动时与每小时刷新
    @Published var smartItems: [AppItem] = []
    /// 当前悬停的应用（竖栏内浮现名称胶囊用，绝不改窗口尺寸）
    @Published private(set) var hoveredApp: AppItem?
    private var hoverClearWorkItem: DispatchWorkItem?

    /// 悬停名称防抖：进入立即显示；离开延迟 120ms 再清除，
    /// 鼠标在相邻图标间移动时胶囊不消失/重现闪烁；同值不发布。
    func setHoveredApp(_ item: AppItem?) {
        hoverClearWorkItem?.cancel()
        hoverClearWorkItem = nil
        if let item {
            if hoveredApp?.path != item.path { hoveredApp = item }
        } else if hoveredApp != nil {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.hoverClearWorkItem = nil
                if self.hoveredApp != nil { self.hoveredApp = nil }
            }
            hoverClearWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12,
                                          execute: work)
        }
    }

    /// 立即清除悬停（移除应用/收起竖栏时）
    func clearHoveredApp() {
        hoverClearWorkItem?.cancel()
        hoverClearWorkItem = nil
        if hoveredApp != nil { hoveredApp = nil }
    }

    /// 收起状态同值不发布，避免整栏无谓重绘
    func setRailCollapsed(_ collapsed: Bool) {
        if railCollapsed != collapsed { railCollapsed = collapsed }
        if collapsed { clearHoveredApp() }
    }
    /// 当前打开的弹出小面板（nil = 关闭）
    @Published var popover: PopoverKind?
    /// 竖栏贴左 / 贴右，持久化
    @Published var side: RailSide = .right {
        didSet { UserDefaults.standard.set(side.rawValue, forKey: sideKey) }
    }
    /// 自动隐藏开关（默认开）：鼠标离开 4 秒后收成贴边细条
    @Published var autoHide: Bool = true {
        didSet { UserDefaults.standard.set(autoHide, forKey: autoHideKey) }
    }
    /// 竖栏玻璃不透明度默认值（1.0 = 现有默认外观）
    static let defaultRailOpacity: Double = 1.0
    /// 竖栏玻璃不透明度（0.30–1.0，设置「侧边外观」滑杆实时调整并持久化）
    @Published var railOpacity: Double = 1.0 {
        didSet {
            let clamped = min(1.0, max(0.30, railOpacity))
            if clamped != railOpacity { railOpacity = clamped }
            UserDefaults.standard.set(clamped, forKey: railOpacityKey)
        }
    }

    /// 侧边外观恢复默认：透明度回到默认值
    func resetRailOpacity() {
        railOpacity = Self.defaultRailOpacity
    }
    /// 竖栏当前是否收起为贴边细条（AppDelegate 维护，视图据此显示把手圆点）
    @Published var railCollapsed = false
    /// 竖栏高度，由 AppDelegate 按屏幕可见区域设置
    @Published var railHeight: CGFloat =
        Design.railIdealHeight(hasCountdown: CountdownModel.shared.hasCountdown)

    private let defaultsKey = "deskIsland.items.v1"
    private let sideKey = "deskIsland.railSide"
    private let autoHideKey = "deskIsland.autoHide"
    private let railOpacityKey = "deskIsland.railOpacity"
    private let launchCountsKey = "deskIsland.launchCounts.v1"
    private let pinnedPathsKey = "deskIsland.pinnedPaths.v1"
    private let excludedPathsKey = "deskIsland.excludedPaths.v1"

    /// 从竖栏启动应用的次数（路径 -> 次数），智能位评分的重要依据
    private var launchCounts: [String: Int] = [:]
    /// 已「固定」转为手动的应用路径（不再参与智能位竞争）
    private var pinnedPaths: Set<String> = []
    /// 从智能位移除过的应用路径（不再自动选入）
    private var excludedPaths: Set<String> = []
    private var smartRefreshTimer: Timer?

    /// 竖栏实际显示的应用：前 2 智能位 + 手动应用（去重），共最多 14 个
    var displayItems: [AppItem] {
        var result = smartItems
        for item in items where !result.contains(where: { $0.path == item.path }) {
            result.append(item)
        }
        return Array(result.prefix(Design.appSlotCount))
    }

    /// 某个应用是否占智能位
    func isSmart(_ item: AppItem) -> Bool {
        smartItems.contains { $0.path == item.path }
    }

    func togglePopover(_ kind: PopoverKind) {
        popover = (popover == kind) ? nil : kind
    }

    private init() {
        if UserDefaults.standard.object(forKey: autoHideKey) != nil {
            autoHide = UserDefaults.standard.bool(forKey: autoHideKey)
        }
        if UserDefaults.standard.object(forKey: railOpacityKey) != nil {
            railOpacity = min(1.0, max(0.30,
                UserDefaults.standard.double(forKey: railOpacityKey)))
        }
        if let raw = UserDefaults.standard.string(forKey: sideKey),
           let savedSide = RailSide(rawValue: raw) {
            side = savedSide
        }
        launchCounts = UserDefaults.standard.dictionary(forKey: launchCountsKey)?
            .compactMapValues { ($0 as? NSNumber)?.intValue } ?? [:]
        pinnedPaths = Set(UserDefaults.standard.stringArray(forKey: pinnedPathsKey) ?? [])
        excludedPaths = Set(UserDefaults.standard.stringArray(forKey: excludedPathsKey) ?? [])
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode([AppItem].self, from: data),
           !decoded.isEmpty {
            items = decoded
        } else {
            items = Store.defaultItems()
        }
        refreshSmartSlots()
        // 每小时按最新使用情况刷新智能位
        smartRefreshTimer = Timer.scheduledTimer(withTimeInterval: 3600,
                                                 repeats: true) { [weak self] _ in
            self?.refreshSmartSlots()
        }
    }

    /// 首次启动：自动找出 Mac 上已安装的常用应用
    static func defaultItems() -> [AppItem] {
        let candidates = ["ChatGPT", "Claude", "Gemini", "豆包",
                          "DeepSeek Harness", "WorkBuddy", "Antigravity", "Codex"]
        let searchDirs = ["/Applications",
                          NSHomeDirectory() + "/Applications"]
        var found: [AppItem] = []
        for name in candidates {
            for dir in searchDirs {
                let path = "\(dir)/\(name).app"
                if FileManager.default.fileExists(atPath: path) {
                    found.append(AppItem(name: name, path: path))
                    break
                }
            }
        }
        if found.count < 4 {
            let systemApps: [(String, String)] = [
                ("Safari", "/Applications/Safari.app"),
                ("邮件", "/System/Applications/Mail.app"),
                ("日历", "/System/Applications/Calendar.app"),
                ("备忘录", "/System/Applications/Notes.app"),
                ("音乐", "/System/Applications/Music.app"),
                ("访达", "/System/Library/CoreServices/Finder.app"),
            ]
            for (name, path) in systemApps where FileManager.default.fileExists(atPath: path) {
                if !found.contains(where: { $0.path == path }) {
                    found.append(AppItem(name: name, path: path))
                }
            }
        }
        return Array(found.prefix(10))
    }

    // MARK: 智能位（前 2 位按使用情况自动选）

    /// 候选应用池：手动应用 + 默认候选 + /Applications 与系统应用目录扫描
    private func candidateApps() -> [AppItem] {
        var pool: [AppItem] = []
        var seen = Set<String>()
        func consider(name: String, path: String) {
            guard !seen.contains(path) else { return }
            guard FileManager.default.fileExists(atPath: path) else { return }
            seen.insert(path)
            pool.append(AppItem(name: name, path: path))
        }
        for item in items { consider(name: item.name, path: item.path) }
        for item in Store.defaultItems() { consider(name: item.name, path: item.path) }
        let dirs = ["/Applications", NSHomeDirectory() + "/Applications",
                    "/System/Applications"]
        for dir in dirs {
            let entries = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            for entry in entries where entry.hasSuffix(".app") {
                let name = String(entry.dropLast(4))
                consider(name: name, path: "\(dir)/\(entry)")
            }
        }
        return pool
    }

    /// 使用评分：本应用内启动计数（权重最高）+ Spotlight 使用次数 + 最近使用新鲜度。
    /// 数据不足时分数接近 0，靠候选顺序兜底（即原默认候选顺序）。
    private func usageScore(for item: AppItem) -> Double {
        var score = Double(launchCounts[item.path] ?? 0) * 10.0
        if let mdItem = MDItemCreateWithURL(kCFAllocatorDefault,
                                            URL(fileURLWithPath: item.path) as CFURL) {
            if let useCount = MDItemCopyAttribute(mdItem, "kMDItemUseCount" as CFString) as? NSNumber {
                score += log1p(useCount.doubleValue) * 3.0
            }
            if let lastUsed = MDItemCopyAttribute(mdItem, "kMDItemLastUsedDate" as CFString) as? Date {
                let days = max(0, Date().timeIntervalSince(lastUsed) / 86400)
                score += 8.0 * exp(-days / 14.0)
            }
        }
        return score
    }

    /// 刷新智能位：从候选池选评分最高的 2 个（排除已固定/已移除/浮岛自身）
    func refreshSmartSlots() {
        let ownPath = Bundle.main.bundlePath
        let pool = candidateApps().filter {
            $0.path != ownPath
                && !pinnedPaths.contains($0.path)
                && !excludedPaths.contains($0.path)
        }
        let ranked = pool.enumerated()
            .map { (index: $0.offset, item: $0.element, score: usageScore(for: $0.element)) }
            .sorted { lhs, rhs in
                if abs(lhs.score - rhs.score) > 0.001 { return lhs.score > rhs.score }
                return lhs.index < rhs.index
            }
        smartItems = ranked.prefix(Design.smartSlotCount).map { $0.item }
    }

    /// 把智能位应用固定为手动（排到手动区最前，不再参与智能竞争）
    func pin(_ item: AppItem) {
        pinnedPaths.insert(item.path)
        UserDefaults.standard.set(Array(pinnedPaths), forKey: pinnedPathsKey)
        items.removeAll { $0.path == item.path }
        items.insert(item, at: 0)
        refreshSmartSlots()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    func add(url: URL) {
        guard url.pathExtension == "app" else { return }
        guard displayItems.count < Design.appSlotCount else { return }
        guard !displayItems.contains(where: { $0.path == url.path }) else { return }
        // 手动添加过的应用若曾被从智能位移除，恢复其资格
        if excludedPaths.contains(url.path) {
            excludedPaths.remove(url.path)
            UserDefaults.standard.set(Array(excludedPaths), forKey: excludedPathsKey)
        }
        let name = url.deletingPathExtension().lastPathComponent
        items.append(AppItem(name: name, path: url.path))
    }

    func remove(_ item: AppItem) {
        if isSmart(item) && !items.contains(where: { $0.path == item.path }) {
            // 纯智能位应用：记入排除名单，刷新后由下一个高分应用补位
            excludedPaths.insert(item.path)
            UserDefaults.standard.set(Array(excludedPaths), forKey: excludedPathsKey)
            refreshSmartSlots()
        } else {
            items.removeAll { $0.path == item.path }
            if isSmart(item) {
                excludedPaths.insert(item.path)
                UserDefaults.standard.set(Array(excludedPaths), forKey: excludedPathsKey)
                refreshSmartSlots()
            }
        }
        if hoveredApp?.path == item.path { clearHoveredApp() }
    }

    func launch(_ item: AppItem) {
        launchCounts[item.path, default: 0] += 1
        UserDefaults.standard.set(launchCounts, forKey: launchCountsKey)
        let url = URL(fileURLWithPath: item.path)
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
    }

    func addViaPanel() {
        guard displayItems.count < Design.appSlotCount else { return }
        let panel = NSOpenPanel()
        panel.title = L10n.shared.t("选择要添加的应用", "Choose Apps to Add")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK {
            panel.urls.forEach { add(url: $0) }
        }
    }
}


// MARK: - 按天倒计时（可选项目，显示在竖栏最底部）

/// 一个倒计时项目：项目名称 + 目标日期（按自然日计）
struct CountdownItem: Codable, Equatable {
    var name: String
    var targetDate: Date
}

/// 倒计时模型：添加后竖栏底部显示大号天数 + 项目名；
/// 未添加（item 为 nil）时竖栏完全不显示该区域、不预留高度。
/// 天数 = 目标日期与今天的自然日差，跨天自动刷新。
final class CountdownModel: ObservableObject {
    static let shared = CountdownModel()

    /// 当前倒计时项目（nil = 未添加），持久化
    @Published var item: CountdownItem? {
        didSet { save() }
    }
    /// 设置面板编辑草稿（点保存才生效，关掉设置不改原项目）
    @Published var draftName: String = ""
    @Published var draftDate: Date = Date()
    /// 今天零点（自然日基准）；跨天/唤醒时刷新，驱动天数重算
    @Published private(set) var todayStart: Date =
        Calendar.current.startOfDay(for: Date())

    private let defaultsKey = "deskIsland.countdown.v1"
    private var refreshTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    var hasCountdown: Bool { item != nil }

    /// 距目标日期的自然日数：正数 = 还剩，0 = 就是今天，负数 = 已过
    var daysRemaining: Int? {
        guard let item else { return nil }
        let target = Calendar.current.startOfDay(for: item.targetDate)
        return Calendar.current.dateComponents([.day],
                                               from: todayStart,
                                               to: target).day ?? 0
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? JSONDecoder().decode(CountdownItem.self,
                                                 from: data) {
            item = saved
        }
        syncDraft()
        // 跨天自动刷新：系统日期变更通知 + 每 5 分钟兜底检查 + 睡眠唤醒
        observers.append(NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshToday() })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.refreshToday() })
        let timer = Timer.scheduledTimer(withTimeInterval: 300,
                                         repeats: true) { [weak self] _ in
            self?.refreshToday()
        }
        timer.tolerance = 60
        refreshTimer = timer
    }

    private func refreshToday() {
        let start = Calendar.current.startOfDay(for: Date())
        if start != todayStart { todayStart = start }
    }

    /// 打开设置前把草稿同步为当前项目（未添加时草稿为空、日期为今天）
    func syncDraft() {
        let name = item?.name ?? ""
        if draftName != name { draftName = name }
        if let target = item?.targetDate {
            if draftDate != target { draftDate = target }
        } else if !Calendar.current.isDateInToday(draftDate) {
            draftDate = Date()
        }
    }

    /// 草稿是否可保存（项目名非空）
    var canSaveDraft: Bool {
        !draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 保存草稿为当前倒计时（添加或编辑）
    func saveDraft() {
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        item = CountdownItem(
            name: name,
            targetDate: Calendar.current.startOfDay(for: draftDate))
        syncDraft()
    }

    /// 删除倒计时（竖栏底部区域随之消失、高度收回）
    func delete() {
        item = nil
        syncDraft()
    }

    private func save() {
        if let item, let data = try? JSONEncoder().encode(item) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        }
    }
}


// MARK: - 专注（完整移植用户自己的「呼吸」App：白色顶部专注条）

extension Notification.Name {
    /// 提醒方式为「仅图标」时，请 AppDelegate 闪烁菜单栏图标
    static let deskIslandFlashIcon = Notification.Name("deskIslandFlashIcon")
}

enum FocusMode {
    case focus
    case nap

    var label: String {
        switch self {
        case .focus: return L10n.shared.t("专注", "Focus")
        case .nap: return L10n.shared.t("小憩", "Nap")
        }
    }
}

/// 到点提醒方式（与「呼吸」设置一致）
enum ReminderMode: String, CaseIterable {
    case fullscreen = "全屏"
    case floating = "浮窗"
    case notification = "通知"
    case iconOnly = "仅图标"

    var displayName: String {
        switch self {
        case .fullscreen: return L10n.shared.t("全屏", "Full Screen")
        case .floating: return L10n.shared.t("浮窗", "Floating")
        case .notification: return L10n.shared.t("通知", "Notification")
        case .iconOnly: return L10n.shared.t("仅图标", "Icon Only")
        }
    }
}

/// 全屏提醒背景氛围
enum FullscreenTheme: String, CaseIterable {
    case aurora = "极光"
    case mist = "晨雾"
    case dusk = "暮色"
    case ink = "墨夜"

    var gradientColors: [Color] {
        switch self {
        case .aurora:
            return [Color(red: 0.05, green: 0.35, blue: 0.38),
                    Color(red: 0.15, green: 0.75, blue: 0.55),
                    Color(red: 0.45, green: 0.35, blue: 0.85)]
        case .mist:
            return [Color(red: 0.82, green: 0.88, blue: 0.92),
                    Color(red: 0.65, green: 0.78, blue: 0.85),
                    Color(red: 0.90, green: 0.85, blue: 0.80)]
        case .dusk:
            return [Color(red: 0.25, green: 0.15, blue: 0.45),
                    Color(red: 0.85, green: 0.35, blue: 0.40),
                    Color(red: 0.98, green: 0.65, blue: 0.35)]
        case .ink:
            return [Color(red: 0.03, green: 0.04, blue: 0.08),
                    Color(red: 0.08, green: 0.12, blue: 0.22),
                    Color(red: 0.02, green: 0.02, blue: 0.05)]
        }
    }

    var displayName: String {
        switch self {
        case .aurora: return L10n.shared.t("极光", "Aurora")
        case .mist: return L10n.shared.t("晨雾", "Mist")
        case .dusk: return L10n.shared.t("暮色", "Dusk")
        case .ink: return L10n.shared.t("墨夜", "Ink")
        }
    }

    var isLight: Bool { self == .mist }
}

/// 提醒类型：专注完成 / 小憩结束 / 久坐休息（专注内）/
/// 独立久坐提醒 / 睡觉提醒（后两者默认开启，不依赖专注）
enum ReminderKind {
    case focusDone
    case napDone
    case sedentary
    case sedentaryBreak
    case bedtime
}

/// 专注预设：事项名 + 分钟数，可在设置里增删改、顶栏一键开始
struct FocusPreset: Codable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var minutes: Int
}

/// 一次专注会话记录（统计用）：开始日期、事项、计划/实际、完成或取消
struct FocusSessionRecord: Codable, Identifiable {
    var id: UUID = UUID()
    var startDate: Date
    var task: String
    var plannedMinutes: Int
    var actualSeconds: Int
    var completed: Bool
}

final class FocusModel: ObservableObject {
    static let shared = FocusModel()

    // MARK: 运行状态
    @Published var taskText: String = ""
    @Published var selectedMinutes: Int = 30
    @Published var isRunning: Bool = false
    @Published var isPaused: Bool = false
    @Published var remainingSeconds: Int = 0
    @Published var totalSeconds: Int = 0
    @Published var mode: FocusMode = .focus
    /// 顶部专注条是否展开（收进菜单栏时为 false）
    @Published var barVisible: Bool = false
    /// 设置面板是否打开
    @Published var settingsVisible: Bool = false
    /// 当前提醒（全屏/浮窗呈现），nil = 无
    @Published var reminderKind: ReminderKind?
    /// 今日完成数（左端圆形徽章）
    @Published var completedCount: Int = 0 {
        didSet { defaults.set(completedCount, forKey: Keys.completedCount) }
    }
    /// 久坐休息倒计时（秒），>0 时提醒里显示
    @Published var restRemainingSeconds: Int = 0

    // MARK: 设置（持久化，默认值与「呼吸」一致）
    /// 持续专注时长（分钟）：连续操作达到此时长，提示起身活动
    @Published var sedentaryMinutes: Int = 30 {
        didSet { defaults.set(sedentaryMinutes, forKey: Keys.sedentary) }
    }
    /// 休息时长（分钟）：饮水、伸展、远眺
    @Published var restMinutes: Int = 2 {
        didSet { defaults.set(restMinutes, forKey: Keys.rest) }
    }
    /// 离开判定阈值（秒）：空闲超过此时长视为离席，专注计时归零
    @Published var awayThresholdSeconds: Int = 60 {
        didSet { defaults.set(awayThresholdSeconds, forKey: Keys.away) }
    }
    /// 面板通透度 0...1（默认 96%）
    @Published var opacity: Double = 0.96 {
        didSet { defaults.set(opacity, forKey: Keys.opacity) }
    }
    /// 面板宽度（默认 1360）
    @Published var barWidth: Double = 1360 {
        didSet { defaults.set(barWidth, forKey: Keys.width) }
    }
    /// 显示比例（默认 100%）
    @Published var scale: Double = 1.0 {
        didSet { defaults.set(scale, forKey: Keys.scale) }
    }
    @Published var reminderMode: ReminderMode = .fullscreen {
        didSet { defaults.set(reminderMode.rawValue, forKey: Keys.reminderMode) }
    }
    @Published var fullscreenTheme: FullscreenTheme = .aurora {
        didSet { defaults.set(fullscreenTheme.rawValue, forKey: Keys.theme) }
    }
    /// 专注预设列表（持久化，首次启动给 3 个示例）
    @Published var presets: [FocusPreset] = [] {
        didSet { savePresets() }
    }
    /// 专注会话记录（持久化，统计用）
    @Published var sessions: [FocusSessionRecord] = [] {
        didSet { saveSessions() }
    }
    /// 设置里新增预设的草稿
    @Published var presetDraftName: String = ""
    @Published var presetDraftMinutes: Int = 25

    /// 自定义时长（分钟，绿色小圆点旁，默认 4）
    @Published var customMinutes: Int = 4 {
        didSet { defaults.set(customMinutes, forKey: Keys.custom) }
    }

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let sedentary = "deskIsland.focus.sedentaryMinutes"
        static let rest = "deskIsland.focus.restMinutes"
        static let away = "deskIsland.focus.awayThresholdSeconds"
        static let opacity = "deskIsland.focus.opacity"
        static let width = "deskIsland.focus.barWidth"
        static let scale = "deskIsland.focus.scale"
        static let reminderMode = "deskIsland.focus.reminderMode"
        static let theme = "deskIsland.focus.fullscreenTheme"
        static let custom = "deskIsland.focus.customMinutes"
        static let completedCount = "deskIsland.focus.completedCount"
        static let completedDate = "deskIsland.focus.completedDate"
        static let presets = "deskIsland.focus.presets"
        static let sessions = "deskIsland.focus.sessions"
    }

    private var timer: Timer?
    private var endDate: Date?
    /// 连续专注累计秒数（久坐提醒用）
    private var continuousFocusSeconds: Int = 0
    private var resting = false
    /// 当前会话开始时间与计划分钟（记录统计用）
    private var sessionStartDate: Date?
    private var sessionPlannedMinutes: Int = 0
    private var sessionTask: String = ""

    private init() {
        if defaults.object(forKey: Keys.sedentary) != nil {
            sedentaryMinutes = defaults.integer(forKey: Keys.sedentary)
        }
        if defaults.object(forKey: Keys.rest) != nil {
            restMinutes = defaults.integer(forKey: Keys.rest)
        }
        if defaults.object(forKey: Keys.away) != nil {
            awayThresholdSeconds = defaults.integer(forKey: Keys.away)
        }
        if defaults.object(forKey: Keys.opacity) != nil {
            opacity = defaults.double(forKey: Keys.opacity)
        }
        if defaults.object(forKey: Keys.width) != nil {
            barWidth = defaults.double(forKey: Keys.width)
        }
        if defaults.object(forKey: Keys.scale) != nil {
            scale = defaults.double(forKey: Keys.scale)
        }
        if let raw = defaults.string(forKey: Keys.reminderMode),
           let value = ReminderMode(rawValue: raw) {
            reminderMode = value
        }
        if let raw = defaults.string(forKey: Keys.theme),
           let value = FullscreenTheme(rawValue: raw) {
            fullscreenTheme = value
        }
        if defaults.object(forKey: Keys.custom) != nil {
            customMinutes = max(1, defaults.integer(forKey: Keys.custom))
        }
        // 今日完成数：跨天归零
        let today = Self.dayString()
        if defaults.string(forKey: Keys.completedDate) == today {
            completedCount = defaults.integer(forKey: Keys.completedCount)
        } else {
            completedCount = 0
            defaults.set(today, forKey: Keys.completedDate)
            defaults.set(0, forKey: Keys.completedCount)
        }
        // 预设：首次启动给 3 个示例，之后以用户保存的为准（删空也不再补）
        if let data = defaults.data(forKey: Keys.presets),
           let saved = try? JSONDecoder().decode([FocusPreset].self, from: data) {
            presets = saved
        } else {
            presets = [
                FocusPreset(name: "深度工作", minutes: 30),
                FocusPreset(name: "阅读", minutes: 25),
                FocusPreset(name: "运动", minutes: 20),
            ]
        }
        if let data = defaults.data(forKey: Keys.sessions),
           let saved = try? JSONDecoder().decode([FocusSessionRecord].self,
                                                  from: data) {
            sessions = saved
        }
    }

    private func savePresets() {
        if let data = try? JSONEncoder().encode(presets) {
            defaults.set(data, forKey: Keys.presets)
        }
    }

    private func saveSessions() {
        // 只保留最近 500 条，避免无限增长
        let trimmed = Array(sessions.suffix(500))
        if let data = try? JSONEncoder().encode(trimmed) {
            defaults.set(data, forKey: Keys.sessions)
        }
    }

    private static func dayString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    var displayTitle: String {
        let trimmed = taskText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return mode.label
    }

    var remainingText: String {
        String(format: "%02d:%02d", remainingSeconds / 60, remainingSeconds % 60)
    }

    var restRemainingText: String {
        String(format: "%02d:%02d", restRemainingSeconds / 60, restRemainingSeconds % 60)
    }

    // MARK: 顶栏开关

    func toggleBar() {
        barVisible.toggle()
        if !barVisible { settingsVisible = false }
    }

    func showBar() { barVisible = true }

    /// 收进菜单栏（减号按钮）
    func collapseBar() {
        barVisible = false
        settingsVisible = false
    }

    // MARK: 会话控制

    /// 回车确认：用当前选中时长开始
    func startFocus() {
        start(minutes: selectedMinutes, mode: .focus)
    }

    /// 点表盘时长：选中并立即开始
    func start(minutes: Int) {
        selectedMinutes = minutes
        start(minutes: minutes, mode: .focus)
    }

    func startCustom() {
        selectedMinutes = customMinutes
        start(minutes: customMinutes, mode: .focus)
    }

    func adjustCustom(by delta: Int) {
        customMinutes = min(180, max(1, customMinutes + delta))
    }

    /// 月亮按钮：小憩 15 分钟
    func startNap() {
        barVisible = true
        start(minutes: 15, mode: .nap)
    }

    private func start(minutes: Int, mode: FocusMode) {
        // 已有专注在跑又开始新的：旧会话按取消记录
        if isRunning, self.mode == .focus {
            recordSession(completed: false)
        }
        requestNotificationAuthorization()
        sessionStartDate = Date()
        sessionPlannedMinutes = max(minutes, 1)
        self.mode = mode
        sessionTask = displayTitle
        barVisible = true
        reminderKind = nil
        resting = false
        restRemainingSeconds = 0
        totalSeconds = max(minutes, 1) * 60
        remainingSeconds = totalSeconds
        isPaused = false
        isRunning = true
        endDate = Date().addingTimeInterval(TimeInterval(totalSeconds))
        scheduleTimer()
    }

    func pause() {
        guard isRunning, !isPaused else { return }
        updateRemaining()
        isPaused = true
        timer?.invalidate()
        timer = nil
        endDate = nil
    }

    func resume() {
        guard isRunning, isPaused, !resting else { return }
        isPaused = false
        endDate = Date().addingTimeInterval(TimeInterval(remainingSeconds))
        scheduleTimer()
    }

    func togglePause() {
        isPaused ? resume() : pause()
    }

    /// 「完成 ✓」：计数 +1，回到输入态
    func complete() {
        if mode == .focus {
            recordSession(completed: true)
            rolloverCountIfNeeded()
            completedCount += 1
        }
        stopSession()
        taskText = ""
        continuousFocusSeconds = 0
    }

    /// 手动结束（不计数、不提醒；统计里记为取消）
    func stop() {
        if isRunning, mode == .focus {
            recordSession(completed: false)
        }
        stopSession()
        continuousFocusSeconds = 0
    }

    private func stopSession() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        isRunning = false
        isPaused = false
        resting = false
        restRemainingSeconds = 0
        remainingSeconds = 0
        totalSeconds = 0
    }

    /// 把当前会话写入统计记录（实际时长 = 计划总秒数 − 剩余秒数，暂停不计）
    private func recordSession(completed: Bool) {
        guard let start = sessionStartDate else { return }
        sessionStartDate = nil
        let actual = max(0, totalSeconds - remainingSeconds)
        sessions.append(FocusSessionRecord(
            startDate: start,
            task: sessionTask.isEmpty ? mode.label : sessionTask,
            plannedMinutes: sessionPlannedMinutes,
            actualSeconds: actual,
            completed: completed))
    }

    // MARK: 预设

    /// 示例预设名双语显示（用户改过名的原样显示）
    func presetDisplayName(_ preset: FocusPreset) -> String {
        switch preset.name {
        case "深度工作": return L10n.shared.t("深度工作", "Deep Work")
        case "阅读": return L10n.shared.t("阅读", "Reading")
        case "运动": return L10n.shared.t("运动", "Exercise")
        default: return preset.name
        }
    }

    /// 一键选用预设：填入事项 + 时长并直接开始
    func startPreset(_ preset: FocusPreset) {
        taskText = presetDisplayName(preset)
        selectedMinutes = preset.minutes
        settingsVisible = false
        start(minutes: preset.minutes, mode: .focus)
    }

    func addPresetFromDraft() {
        let name = presetDraftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        presets.append(FocusPreset(name: name,
                                   minutes: min(180, max(1, presetDraftMinutes))))
        presetDraftName = ""
    }

    func updatePreset(id: UUID, name: String? = nil, minutes: Int? = nil) {
        guard let index = presets.firstIndex(where: { $0.id == id }) else { return }
        if let name { presets[index].name = name }
        if let minutes {
            presets[index].minutes = min(180, max(1, minutes))
        }
    }

    func deletePreset(id: UUID) {
        presets.removeAll { $0.id == id }
    }

    // MARK: 统计

    private func minutesText(seconds: Int) -> String {
        let minutes = Int((Double(seconds) / 60).rounded())
        return L10n.shared.t("\(minutes) 分钟", "\(minutes) min")
    }

    /// 今日专注分钟（完成 + 取消的实际时长合计）
    var todayFocusMinutesText: String {
        let calendar = Calendar.current
        let seconds = sessions
            .filter { calendar.isDateInToday($0.startDate) }
            .reduce(0) { $0 + $1.actualSeconds }
        return minutesText(seconds: seconds)
    }

    /// 本周专注分钟（自然周）
    var weekFocusMinutesText: String {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: Date())
        else { return minutesText(seconds: 0) }
        let seconds = sessions
            .filter { interval.contains($0.startDate) }
            .reduce(0) { $0 + $1.actualSeconds }
        return minutesText(seconds: seconds)
    }

    /// 累计完成次数（与会话记录一致）
    var totalCompletedCount: Int {
        sessions.filter { $0.completed }.count
    }

    /// 累计专注分钟
    var totalFocusMinutesText: String {
        minutesText(seconds: sessions.reduce(0) { $0 + $1.actualSeconds })
    }

    /// 最近 7 天（含今天）每天专注分钟，旧→新
    var last7DaysMinutes: [(date: Date, minutes: Double)] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today)
                ?? today
            let seconds = sessions
                .filter { calendar.isDate($0.startDate, inSameDayAs: day) }
                .reduce(0) { $0 + $1.actualSeconds }
            return (date: day, minutes: Double(seconds) / 60)
        }
    }

    /// 最近 7 天单日最大分钟（柱状图比例，至少 1 防除零）
    var last7DaysMaxMinutes: Double {
        max(last7DaysMinutes.map { $0.minutes }.max() ?? 0, 1)
    }

    /// 按事项汇总 Top 3（总分钟降序）
    var topTasks: [(task: String, minutesText: String, count: Int)] {
        var grouped: [String: (seconds: Int, count: Int)] = [:]
        for session in sessions {
            var entry = grouped[session.task] ?? (seconds: 0, count: 0)
            entry.seconds += session.actualSeconds
            if session.completed { entry.count += 1 }
            grouped[session.task] = entry
        }
        return grouped
            .sorted { $0.value.seconds > $1.value.seconds }
            .prefix(3)
            .map { (task: $0.key,
                    minutesText: minutesText(seconds: $0.value.seconds),
                    count: $0.value.count) }
    }

    private func rolloverCountIfNeeded() {
        let today = Self.dayString()
        if defaults.string(forKey: Keys.completedDate) != today {
            defaults.set(today, forKey: Keys.completedDate)
            completedCount = 0
        }
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let newTimer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func updateRemaining() {
        guard let endDate else { return }
        let value = max(0, Int(ceil(endDate.timeIntervalSinceNow)))
        if value != remainingSeconds { remainingSeconds = value }
    }

    private func tick() {
        // 久坐休息倒计时
        if resting {
            restRemainingSeconds = max(0, restRemainingSeconds - 1)
            if restRemainingSeconds <= 0 {
                endRest()
            }
            return
        }
        guard isRunning, !isPaused else { return }

        // 离开判定：空闲超过阈值视为离席，专注计时归零
        if mode == .focus, awayThresholdSeconds > 0 {
            let idle = CGEventSource.secondsSinceLastEventType(
                .combinedSessionState,
                eventType: CGEventType(rawValue: UInt32.max)!
            )
            if idle > Double(awayThresholdSeconds) {
                stop()
                return
            }
        }

        updateRemaining()

        // 久坐提醒：连续专注达到设定时长
        if mode == .focus, sedentaryMinutes > 0 {
            continuousFocusSeconds += 1
            if continuousFocusSeconds >= sedentaryMinutes * 60 {
                continuousFocusSeconds = 0
                beginRest()
                return
            }
        }

        if remainingSeconds <= 0 {
            finishNaturally()
        }
    }

    /// 久坐到点：暂停专注，进入休息倒计时并按提醒方式提示
    private func beginRest() {
        updateRemaining()
        resting = true
        isPaused = true
        endDate = nil
        restRemainingSeconds = max(restMinutes, 1) * 60
        presentReminder(.sedentary)
        scheduleTimer()
    }

    private func endRest() {
        resting = false
        restRemainingSeconds = 0
        reminderKind = nil
        // 休息结束自动继续专注
        if isRunning {
            isPaused = false
            endDate = Date().addingTimeInterval(TimeInterval(remainingSeconds))
            scheduleTimer()
        }
    }

    /// 关闭提醒（全屏点任意处 / 浮窗关闭按钮）
    func dismissReminder() {
        if resting {
            endRest()
        } else {
            reminderKind = nil
        }
    }

    private func finishNaturally() {
        let finishedMode = mode
        if finishedMode == .focus {
            recordSession(completed: true)
            rolloverCountIfNeeded()
            completedCount += 1
            continuousFocusSeconds = 0
        }
        stopSession()
        if finishedMode == .focus {
            taskText = ""
        }
        presentReminder(finishedMode == .nap ? .napDone : .focusDone)
    }

    /// 按设置里的提醒方式执行：全屏 / 浮窗 / 通知 / 仅图标
    private func presentReminder(_ kind: ReminderKind) {
        switch reminderMode {
        case .fullscreen, .floating:
            reminderKind = kind
        case .notification:
            sendNotification(kind: kind)
            if kind == .sedentary {
                // 通知方式下休息倒计时照常走，顶栏可见
                barVisible = true
            }
        case .iconOnly:
            NotificationCenter.default.post(name: .deskIslandFlashIcon, object: nil)
            if kind == .sedentary {
                barVisible = true
            }
        }
    }

    /// 独立健康提醒（久坐/睡觉）：系统通知必发，
    /// 再按提醒方式叠加全屏/浮窗/仅图标；已有提醒在屏时只发通知不覆盖
    func presentHealthReminder(_ kind: ReminderKind) {
        requestNotificationAuthorization()
        sendNotification(kind: kind)
        switch reminderMode {
        case .fullscreen, .floating:
            if reminderKind == nil {
                reminderKind = kind
            }
        case .notification:
            break
        case .iconOnly:
            NotificationCenter.default.post(name: .deskIslandFlashIcon, object: nil)
        }
    }

    func requestNotificationAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func sendNotification(kind: ReminderKind) {
        let content = UNMutableNotificationContent()
        switch kind {
        case .focusDone:
            content.title = L10n.shared.t("专注完成，呼吸一下",
                                          "Focus complete — take a breath")
            content.body = L10n.shared.t("这一件事告一段落，跟着圆圈呼吸放松。",
                                         "That one thing is done. Breathe with the circle and unwind.")
        case .napDone:
            content.title = L10n.shared.t("小憩结束", "Nap over")
            content.body = L10n.shared.t("休息好了，慢慢回到状态里。",
                                         "Rested and ready — ease back in.")
        case .sedentary:
            content.title = L10n.shared.t("起来活动一下", "Time to move")
            content.body = L10n.shared.t("连续专注已久，饮水、伸展、远眺，让眼睛歇一歇。",
                                         "You've been focusing a while — drink some water, stretch, and rest your eyes.")
        case .sedentaryBreak:
            content.title = L10n.shared.t("起来活动一下", "Time to move")
            content.body = L10n.shared.t("已经连续用电脑好一会儿了，起身活动、喝口水、看看远处。",
                                         "You've been at the computer a while — stand up, drink some water, and look into the distance.")
        case .bedtime:
            content.title = L10n.shared.t("该休息了", "Time to rest")
            content.body = L10n.shared.t("已经到睡觉时间了，放下电脑，呼吸放松一下，准备休息吧。",
                                         "It's bedtime — put the computer down, take a few slow breaths, and get ready to rest.")
        }
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "deskIsland.reminder.\(kind)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { _ in }
    }
}


// MARK: - 健康提醒（久坐 + 睡觉，默认开启，独立于专注）

/// 久坐提醒与睡觉提醒：App 启动即后台监测，不需要打开专注。
/// 活动/空闲用 CGEventSource.secondsSinceLastEventType 公开 API 判断，
/// 无需辅助功能权限。提醒呈现复用 FocusModel 的提醒方式与 UI。
final class HealthReminderModel: ObservableObject {
    static let shared = HealthReminderModel()

    /// 久坐提醒开关（默认开）
    @Published var sedentaryEnabled: Bool = true {
        didSet {
            defaults.set(sedentaryEnabled, forKey: Keys.sedentaryEnabled)
            if sedentaryEnabled {
                FocusModel.shared.requestNotificationAuthorization()
            } else {
                resetSedentary()
            }
        }
    }
    /// 睡觉提醒开关（默认开）
    @Published var bedtimeEnabled: Bool = true {
        didSet {
            defaults.set(bedtimeEnabled, forKey: Keys.bedtimeEnabled)
            if bedtimeEnabled {
                FocusModel.shared.requestNotificationAuthorization()
            }
        }
    }
    /// 睡觉提醒时间（默认 23:00，设置里可调）
    @Published var bedtimeHour: Int = 23 {
        didSet { defaults.set(bedtimeHour, forKey: Keys.bedtimeHour) }
    }
    @Published var bedtimeMinute: Int = 0 {
        didSet { defaults.set(bedtimeMinute, forKey: Keys.bedtimeMinute) }
    }

    /// 设置面板 DatePicker 绑定用（时:分）
    var bedtimeDate: Date {
        get {
            Calendar.current.date(bySettingHour: bedtimeHour,
                                  minute: bedtimeMinute, second: 0,
                                  of: Date()) ?? Date()
        }
        set {
            let parts = Calendar.current.dateComponents([.hour, .minute],
                                                        from: newValue)
            bedtimeHour = parts.hour ?? 23
            bedtimeMinute = parts.minute ?? 0
            // 改了时间：清掉今天的已提醒标记，新时间当天即生效
            if loaded {
                lastBedtimeDay = ""
                lastBedtimeSecondDay = ""
                defaults.removeObject(forKey: Keys.lastBedtimeDay)
                defaults.removeObject(forKey: Keys.lastBedtimeSecondDay)
            }
        }
    }

    /// 睡觉时间文案（如 23:00）
    var bedtimeText: String {
        String(format: "%d:%02d", bedtimeHour, bedtimeMinute)
    }

    private let defaults = UserDefaults.standard
    private enum Keys {
        static let sedentaryEnabled = "deskIsland.health.sedentaryEnabled"
        static let bedtimeEnabled = "deskIsland.health.bedtimeEnabled"
        static let bedtimeHour = "deskIsland.health.bedtimeHour"
        static let bedtimeMinute = "deskIsland.health.bedtimeMinute"
        static let lastBedtimeDay = "deskIsland.health.lastBedtimeDay"
        static let lastBedtimeSecondDay = "deskIsland.health.lastBedtimeSecondDay"
    }

    private var timer: Timer?
    private var lastTickDate: Date?
    private var loaded = false
    /// 连续活跃累计秒数（独立久坐用）
    private var continuousActiveSeconds: Double = 0
    /// 上次独立久坐提醒时间（之后每 5 分钟再提醒，直到休息）
    private var lastSedentaryReminderDate: Date?
    /// 睡觉提醒已发日期（yyyy-MM-dd），当天只发一次 + 可选第二次
    private var lastBedtimeDay: String = ""
    private var lastBedtimeSecondDay: String = ""

    private init() {
        if defaults.object(forKey: Keys.sedentaryEnabled) != nil {
            sedentaryEnabled = defaults.bool(forKey: Keys.sedentaryEnabled)
        }
        if defaults.object(forKey: Keys.bedtimeEnabled) != nil {
            bedtimeEnabled = defaults.bool(forKey: Keys.bedtimeEnabled)
        }
        if defaults.object(forKey: Keys.bedtimeHour) != nil {
            bedtimeHour = min(23, max(0, defaults.integer(forKey: Keys.bedtimeHour)))
        }
        if defaults.object(forKey: Keys.bedtimeMinute) != nil {
            bedtimeMinute = min(59, max(0, defaults.integer(forKey: Keys.bedtimeMinute)))
        }
        lastBedtimeDay = defaults.string(forKey: Keys.lastBedtimeDay) ?? ""
        lastBedtimeSecondDay =
            defaults.string(forKey: Keys.lastBedtimeSecondDay) ?? ""
        loaded = true
    }

    /// App 启动时调用：开始后台监测（默认两提醒都开）
    func start() {
        guard timer == nil else { return }
        if sedentaryEnabled || bedtimeEnabled {
            FocusModel.shared.requestNotificationAuthorization()
        }
        lastTickDate = Date()
        let newTimer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
        // 睡眠唤醒/跨天后立刻检查（睡觉提醒窗口、久坐清零）
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil,
            queue: .main) { [weak self] _ in
            self?.lastTickDate = Date()
            self?.tick()
        }
        NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil,
            queue: .main) { [weak self] _ in
            self?.tick()
        }
    }

    /// 距上次键鼠活动秒数（公开 API，无需辅助功能权限）
    private func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(
            .combinedSessionState,
            eventType: CGEventType(rawValue: UInt32.max)!)
    }

    private func resetSedentary() {
        continuousActiveSeconds = 0
        lastSedentaryReminderDate = nil
    }

    private func tick() {
        let now = Date()
        let dt = min(max(now.timeIntervalSince(lastTickDate ?? now), 0), 30)
        lastTickDate = now
        let idle = idleSeconds()
        checkSedentary(now: now, dt: dt, idle: idle)
        checkBedtime(now: now, idle: idle)
    }

    // MARK: 久坐（独立于专注，默认开，阈值复用久坐设置默认 30 分钟）

    private func checkSedentary(now: Date, dt: Double, idle: Double) {
        guard sedentaryEnabled else { return }
        let focus = FocusModel.shared
        // 专注运行期间不重复触发独立久坐（专注内久坐逻辑优先）；
        // 专注结束从零重新累计、恢复独立监测
        if focus.isRunning {
            resetSedentary()
            return
        }
        // 空闲达到休息时长（默认 2 分钟）或离开判定阈值：视为已休息，清零
        let restThreshold = Double(max(focus.restMinutes, 1) * 60)
        let awayThreshold = Double(max(focus.awayThresholdSeconds, 1))
        if idle >= min(restThreshold, awayThreshold) {
            resetSedentary()
            return
        }
        // 最近有活动才累计；短暂发呆（未达休息阈值）暂停累计不清零
        if idle <= 15 {
            continuousActiveSeconds += dt
        }
        let threshold = Double(max(focus.sedentaryMinutes, 1) * 60)
        guard continuousActiveSeconds >= threshold else { return }
        // 首次到点提醒；之后若继续活跃，每 5 分钟再提醒直到休息
        if let last = lastSedentaryReminderDate,
           now.timeIntervalSince(last) < 5 * 60 {
            return
        }
        // 全屏呼吸/已有提醒在屏时推迟，不打断、不重复弹
        if BreathingModel.shared.isFullscreen || focus.reminderKind != nil {
            return
        }
        lastSedentaryReminderDate = now
        focus.presentHealthReminder(.sedentaryBreak)
    }

    // MARK: 睡觉（默认开，默认 23:00；仍活跃则 30 分钟后再提醒一次）

    private func checkBedtime(now: Date, idle: Double) {
        guard bedtimeEnabled else { return }
        let calendar = Calendar.current
        guard let bedtime = calendar.date(bySettingHour: bedtimeHour,
                                          minute: bedtimeMinute, second: 0,
                                          of: now) else { return }
        let today = Self.dayString(now)
        // 还没到点，或已过提醒窗口（到点后 2 小时）：不打扰
        guard now >= bedtime,
              now < bedtime.addingTimeInterval(2 * 60 * 60) else { return }
        // 人不在电脑前（空闲超 5 分钟）不提醒；回来且仍在窗口内再提醒
        guard idle < 5 * 60 else { return }
        if BreathingModel.shared.isFullscreen
            || FocusModel.shared.reminderKind != nil {
            return
        }
        if lastBedtimeDay != today {
            lastBedtimeDay = today
            defaults.set(today, forKey: Keys.lastBedtimeDay)
            // 已过第二次时间才首次提醒（如 23:45 才打开）：只提醒这一次
            if now >= bedtime.addingTimeInterval(30 * 60) {
                lastBedtimeSecondDay = today
                defaults.set(today, forKey: Keys.lastBedtimeSecondDay)
            }
            FocusModel.shared.presentHealthReminder(.bedtime)
            return
        }
        // 第二次：到点 30 分钟后仍活跃再提醒一次，之后不再打扰
        if lastBedtimeSecondDay != today,
           now >= bedtime.addingTimeInterval(30 * 60) {
            lastBedtimeSecondDay = today
            defaults.set(today, forKey: Keys.lastBedtimeSecondDay)
            FocusModel.shared.presentHealthReminder(.bedtime)
        }
    }

    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}



// MARK: - 重启浮岛（仅菜单栏菜单入口）

enum AppRestart {
    /// 用 /usr/bin/open -n 启动当前 bundle 的新实例，确认启动成功后再
    /// 退出旧实例。路径含中文与空格（「浮岛 Islet.app」）由 Process 的
    /// arguments 数组传参，不经 shell，无需转义。LSUIElement 应用同样适用。
    /// open 失败时不退出，避免重启变关闭。
    static func restart() {
        let bundlePath = Bundle.main.bundlePath
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", bundlePath]
        process.terminationHandler = { proc in
            DispatchQueue.main.async {
                if proc.terminationStatus == 0 {
                    // 给新实例一点启动时间再退旧的，避免两者同时抢菜单栏
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        NSApp.terminate(nil)
                    }
                } else {
                    let alert = NSAlert()
                    alert.messageText = L10n.shared.t("重启失败",
                                                      "Restart Failed")
                    alert.informativeText = L10n.shared.t(
                        "无法重新打开浮岛，请从「应用程序」文件夹手动打开。",
                        "Couldn't reopen Islet — open it manually from Applications.")
                    alert.runModal()
                }
            }
        }
        do {
            try process.run()
        } catch {
            let alert = NSAlert()
            alert.messageText = L10n.shared.t("重启失败", "Restart Failed")
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

// MARK: - 天气（CoreLocation + Open-Meteo 免费接口，无需 key）
//
// v2.2 修复「天气半天加载不出来」。旧逻辑的卡死点：
// 1. 定位授权未决（notDetermined）时只发请求等回调——LSUIElement
//    后台应用的授权弹窗可能根本不出现，用户不点就永远等下去，
//    没有超时、没有兜底，界面一直停在「--° / 天气加载中」；
// 2. requestLocation 既不成功也不失败时同样无限等（无定位超时）；
// 3. URLSession.shared 无超时配置且失败静默 return——请求挂起或
//    失败后不重试，30 分钟刷新定时器还要求 lastCoordinate 非空，
//    一次失败就可能整天没天气；
// 4. 没有缓存，每次启动都从空白开始等整条链路走完。
// 修法：缓存先行立即显示；定位 8 秒超时走兜底链（缓存坐标 →
// IP 定位 → 默认上海），坐标优先级 GPS > IP > 缓存 > 上海，
// 高优先级坐标迟到可覆盖；天气请求 10 秒超时、失败指数退避
// 重试 3 次、之后每 5 分钟重试直到成功、成功后 30 分钟刷新；
// 城市反查与天气请求并行，绝不阻塞温度显示。

final class WeatherStore: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = WeatherStore()

    @Published var temperatureText: String = "--°"
    /// WMO 天气代码（nil = 还没有任何数据，含缓存）
    @Published var conditionCode: Int?
    @Published var cityText: String = ""
    /// 城市是否为定位回退的上海（显示时按语言本地化）
    @Published var isFallbackCity: Bool = false
    @Published var symbolName: String = "cloud.sun.fill"
    /// 未来 3 个时段的 (小时, 温度)，悬停文案按当前语言格式化
    @Published var hourlyForecast: [(Int, Int)] = []
    /// 正在加载/重试（有缓存数据时 UI 不显示菊花，只后台刷新）
    @Published var isLoading: Bool = false
    /// 重试耗尽且无任何数据：UI 显示「天气暂不可用 · 点击重试」
    @Published var loadFailed: Bool = false
    /// 定位授权被拒：tooltip 提示去系统设置开启，兜底照常显示
    @Published var locationDenied: Bool = false
    /// 最近一次失败原因（源名 + 错误简述），失败时 tooltip/小字可见
    @Published var lastErrorText: String = ""
    /// 最近一次成功的数据源名（诊断用）
    @Published var lastSourceText: String = ""

    /// 是否已有可显示的天气数据（缓存或本次请求成功）
    var hasData: Bool { conditionCode != nil }

    var conditionText: String {
        guard let conditionCode else {
            return loadFailed
                ? L10n.shared.t("天气暂不可用", "Weather unavailable")
                : L10n.shared.t("天气加载中", "Loading weather")
        }
        return WeatherStore.describe(code: conditionCode).1
    }

    var displayCityText: String {
        isFallbackCity ? L10n.shared.t("上海", "Shanghai") : cityText
    }

    var hourlyText: String {
        hourlyForecast.map { hour, temp in
            L10n.shared.isChinese ? "\(hour)时 \(temp)°" : "\(hour):00 \(temp)°"
        }.joined(separator: "   ")
    }

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var started = false
    private var lastCoordinate: CLLocationCoordinate2D?
    /// 当前坐标来源优先级：上海兜底 0 < 缓存 1 < IP 定位 2 < GPS 3，
    /// 低优先级坐标不覆盖高优先级，高优先级迟到可以覆盖
    private var coordinateRank = -1
    private var gpsReceivedThisCycle = false
    private var ipFetchInFlight = false
    private var ipFetchWaiters: [(IPLocationResult?) -> Void] = []
    private var failureCount = 0
    private var fetchGeneration = 0
    private var currentTask: URLSessionDataTask?
    private var locationTimeoutWork: DispatchWorkItem?
    private var retryWork: DispatchWorkItem?
    private var refreshWork: DispatchWorkItem?

    // 定位与 IP 都不可用时的最终回退坐标：上海
    private let fallbackCoordinate = CLLocationCoordinate2D(latitude: 31.2304, longitude: 121.4737)
    private let fallbackCity = "上海"
    private let cacheKey = "deskIsland.weatherCache.v1"

    // MARK: 诊断日志 ~/Library/Logs/Islet-weather.log（保留最近 200 行）
    private let logQueue = DispatchQueue(label: "deskIsland.weather.log")
    static var logFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Islet-weather.log")
    }
    func logWeather(_ message: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(stamp)] \(message)"
        logQueue.async {
            let url = WeatherStore.logFileURL
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            var lines: [String] = []
            if let existing = try? String(contentsOf: url, encoding: .utf8) {
                lines = existing.split(separator: "\n").map(String.init)
            }
            lines.append(line)
            if lines.count > 200 { lines = Array(lines.suffix(200)) }
            try? (lines.joined(separator: "\n") + "\n")
                .write(to: url, atomically: true, encoding: .utf8)
        }
    }
    private func setLastError(_ text: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.lastErrorText != text else { return }
            self.lastErrorText = text
        }
    }

    /// 带超时的会话：请求 8 秒、资源 12 秒，绝不无限挂起
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    /// 上次成功天气的持久化缓存：启动立即显示，后台刷新成功再更新
    private struct WeatherCache: Codable {
        var temperatureText: String
        var conditionCode: Int
        var symbolName: String
        var cityText: String
        var isFallbackCity: Bool
        var hourlyHours: [Int]
        var hourlyTemps: [Int]
        var latitude: Double
        var longitude: Double
        var timestamp: TimeInterval
    }

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        loadCache()
    }

    private func loadCache() {
        guard let data = UserDefaults.standard.data(forKey: cacheKey),
              let cache = try? JSONDecoder().decode(WeatherCache.self, from: data)
        else { return }
        temperatureText = cache.temperatureText
        conditionCode = cache.conditionCode
        symbolName = cache.symbolName
        cityText = cache.cityText
        isFallbackCity = cache.isFallbackCity
        hourlyForecast = Array(zip(cache.hourlyHours, cache.hourlyTemps))
        lastCoordinate = CLLocationCoordinate2D(latitude: cache.latitude,
                                                longitude: cache.longitude)
        coordinateRank = 1
    }

    private func saveCache() {
        guard let conditionCode, let coordinate = lastCoordinate else { return }
        let cache = WeatherCache(
            temperatureText: temperatureText,
            conditionCode: conditionCode,
            symbolName: symbolName,
            cityText: cityText,
            isFallbackCity: isFallbackCity,
            hourlyHours: hourlyForecast.map { $0.0 },
            hourlyTemps: hourlyForecast.map { $0.1 },
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            timestamp: Date().timeIntervalSince1970)
        if let data = try? JSONEncoder().encode(cache) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
    }

    func start() {
        guard !started else { return }
        started = true
        beginCycle()
    }

    /// 手动强制刷新（天气区右键 / 菜单栏「刷新天气」/ 点击无数据区）：
    /// 清除失败退避，重新定位（GPS requestLocation + IP 定位并行，
    /// 不等 GPS 超时）并多源重新联网取天气
    func refreshNow() {
        started = true
        logWeather("manual refreshNow (force relocalize + refetch)")
        currentTask?.cancel()
        fetchGeneration += 1
        beginCycle(forceRelocalize: true)
    }

    /// 一轮刷新：有坐标先查天气（缓存/IP/上海都不阻塞），
    /// 同时尝试 GPS 定位，8 秒没结果就走兜底链
    private func beginCycle(forceRelocalize: Bool = false) {
        retryWork?.cancel()
        refreshWork?.cancel()
        locationTimeoutWork?.cancel()
        failureCount = 0
        if forceRelocalize {
            // 降回缓存级：本轮 IP 定位结果可覆盖旧坐标（人可能已换
            // 城市/网络），GPS 迟到成功仍以最高优先级覆盖 IP
            coordinateRank = min(coordinateRank, 1)
        }
        gpsReceivedThisCycle = false
        setLoadFailed(false)
        setLoading(true)

        if let coordinate = lastCoordinate {
            fetchWeather(latitude: coordinate.latitude,
                         longitude: coordinate.longitude)
        } else {
            // 无坐标不卡住：wttr.in 按 IP 直接出天气+城市，
            // GPS/IP 定位迟到成功后再用坐标源覆盖
            logWeather("no coordinate yet, trying wttr.in by IP first")
            fetchWeatherByIPOnly()
        }

        let status = manager.authorizationStatus
        if status == .denied || status == .restricted {
            setLocationDenied(true)
            coordinateRank = min(coordinateRank, 1)
            fallbackToIPOrDefault()
            return
        }
        setLocationDenied(false)
        if status == .notDetermined {
            // macOS 上用 requestAlwaysAuthorization 请求定位授权；
            // 弹窗不出现/用户不点时由下面的 8 秒超时兜底，不再无限等
            manager.requestAlwaysAuthorization()
        } else if isAuthorized(status) {
            manager.requestLocation()
        }
        scheduleLocationTimeout()
        if forceRelocalize {
            // 强制刷新不等 GPS 8 秒超时：IP 定位立即并行发起，
            // 谁先回来谁先出天气（GPS 优先级更高、迟到可覆盖）
            fallbackToIPOrDefault()
        }
    }

    private func isAuthorized(_ status: CLAuthorizationStatus) -> Bool {
        // rawValue 4 = authorizedWhenInUse（部分系统版本会返回）
        status == .authorizedAlways || status.rawValue == 4
    }

    private func scheduleLocationTimeout() {
        locationTimeoutWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.gpsReceivedThisCycle else { return }
            self.logWeather("GPS timeout after 8s, falling back")
            self.fallbackToIPOrDefault()
        }
        locationTimeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: work)
    }

    /// 兜底链：IP 定位（带超时）→ 仍失败且无任何坐标才用上海。
    /// 已有缓存坐标时 IP 成功可覆盖（人可能已换城市），失败保留缓存
    private func fallbackToIPOrDefault() {
        fetchIPLocation { [weak self] result in
            guard let self else { return }
            if let result {
                self.acceptCoordinate(latitude: result.latitude,
                                      longitude: result.longitude,
                                      rank: 2, city: result.city,
                                      isFallback: false)
            } else if self.lastCoordinate == nil {
                self.acceptCoordinate(latitude: self.fallbackCoordinate.latitude,
                                      longitude: self.fallbackCoordinate.longitude,
                                      rank: 0, city: self.fallbackCity,
                                      isFallback: true)
            }
        }
    }

    /// 接受一个坐标并立即查天气；低优先级不覆盖高优先级
    private func acceptCoordinate(latitude: Double, longitude: Double,
                                  rank: Int, city: String?, isFallback: Bool) {
        guard rank >= coordinateRank else { return }
        coordinateRank = rank
        failureCount = 0
        setLoadFailed(false)
        lastCoordinate = CLLocationCoordinate2D(latitude: latitude,
                                                longitude: longitude)
        if let city, !city.isEmpty {
            if cityText != city { cityText = city }
            if isFallbackCity != isFallback { isFallbackCity = isFallback }
        }
        fetchWeather(latitude: latitude, longitude: longitude)
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let status = manager.authorizationStatus
            if self.isAuthorized(status) {
                self.setLocationDenied(false)
                manager.requestLocation()
                if !self.gpsReceivedThisCycle {
                    self.scheduleLocationTimeout()
                }
            } else if status == .denied || status == .restricted {
                self.setLocationDenied(true)
                self.coordinateRank = min(self.coordinateRank, 1)
                self.locationTimeoutWork?.cancel()
                if !self.gpsReceivedThisCycle {
                    self.fallbackToIPOrDefault()
                }
            }
            // notDetermined：什么都不做，8 秒超时负责兜底
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.gpsReceivedThisCycle = true
            self.locationTimeoutWork?.cancel()
            self.setLocationDenied(false)
            // 先查天气，城市名反查并行后补，绝不阻塞温度
            self.acceptCoordinate(latitude: location.coordinate.latitude,
                                  longitude: location.coordinate.longitude,
                                  rank: 3, city: nil, isFallback: false)
            self.reverseGeocode(location)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.gpsReceivedThisCycle else { return }
            // 定位失败立即兜底，不等超时；GPS 迟到成功仍可覆盖
            self.coordinateRank = min(self.coordinateRank, 1)
            self.locationTimeoutWork?.cancel()
            self.fallbackToIPOrDefault()
        }
    }

    private func reverseGeocode(_ location: CLLocation) {
        geocoder.cancelGeocode()
        let locale = Locale(identifier: L10n.shared.isChinese ? "zh_CN" : "en_US")
        let expected = location.coordinate
        geocoder.reverseGeocodeLocation(location, preferredLocale: locale) { [weak self] placemarks, _ in
            guard let placemark = placemarks?.first else { return }
            let city = placemark.locality ?? placemark.administrativeArea ?? ""
            guard !city.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self, let current = self.lastCoordinate,
                      abs(current.latitude - expected.latitude) < 0.01,
                      abs(current.longitude - expected.longitude) < 0.01
                else { return } // 坐标已换新，旧反查结果丢弃
                if self.cityText != city { self.cityText = city }
                if self.isFallbackCity { self.isFallbackCity = false }
                self.saveCache()
            }
        }
    }

    // MARK: IP 定位（免费 HTTPS 接口，带超时，失败再试备用）

    private struct IPLocationResult {
        let latitude: Double
        let longitude: Double
        let city: String
    }

    private struct IPWhoResponse: Decodable {
        let success: Bool?
        let city: String?
        let latitude: Double?
        let longitude: Double?
    }

    private struct IPApiCoResponse: Decodable {
        let city: String?
        let latitude: Double?
        let longitude: Double?
    }

    private func fetchIPLocation(completion: @escaping (IPLocationResult?) -> Void) {
        // 已有 IP 请求在途时排队等同一结果，强制刷新不丢回调
        if ipFetchInFlight {
            ipFetchWaiters.append(completion)
            return
        }
        ipFetchInFlight = true
        let finish: (IPLocationResult?) -> Void = { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { completion(result); return }
                self.ipFetchInFlight = false
                let waiters = self.ipFetchWaiters
                self.ipFetchWaiters = []
                completion(result)
                waiters.forEach { $0(result) }
            }
        }
        guard let url = URL(string: "https://ipwho.is/") else {
            finish(nil)
            return
        }
        session.dataTask(with: url) { [weak self] data, response, _ in
            if let data,
               (response as? HTTPURLResponse)?.statusCode == 200,
               let decoded = try? JSONDecoder().decode(IPWhoResponse.self, from: data),
               decoded.success != false,
               let lat = decoded.latitude, let lon = decoded.longitude {
                self?.logWeather("IP location ok via ipwho.is city=\(decoded.city ?? "")")
                finish(IPLocationResult(latitude: lat, longitude: lon,
                                        city: decoded.city ?? ""))
                return
            }
            // 备用接口 ipapi.co
            guard let self,
                  let backupURL = URL(string: "https://ipapi.co/json/") else {
                finish(nil)
                return
            }
            self.session.dataTask(with: backupURL) { data, response, _ in
                if let data,
                   (response as? HTTPURLResponse)?.statusCode == 200,
                   let decoded = try? JSONDecoder().decode(IPApiCoResponse.self, from: data),
                   let lat = decoded.latitude, let lon = decoded.longitude {
                    self.logWeather("IP location ok via ipapi.co city=\(decoded.city ?? "")")
                    finish(IPLocationResult(latitude: lat, longitude: lon,
                                            city: decoded.city ?? ""))
                } else {
                    self.logWeather("IP location failed (ipwho.is + ipapi.co)")
                    finish(nil)
                }
            }.resume()
        }.resume()
    }

    // MARK: 多数据源轮换（v2.3：中国网络下单一源可能连不上）
    // 源A Open-Meteo → 源B wttr.in（坐标）→ 源C met.no → 源D wttr.in（按IP）
    // 每源超时 8 秒依次尝试，任一成功即显示；全失败才退避重试整轮。

    private struct NormalizedWeather {
        let temperature: Double
        let code: Int // WMO 代码
        let hourly: [(Int, Int)]
        let city: String?
        let latitude: Double?
        let longitude: Double?
    }

    private enum WeatherSource: String, CaseIterable {
        case openMeteo = "Open-Meteo"
        case wttrCoords = "wttr.in"
        case metNo = "met.no"
        case wttrIP = "wttr.in(IP)"
    }

    /// 有坐标时整轮轮换
    private func fetchWeather(latitude: Double, longitude: Double) {
        fetchGeneration += 1
        let generation = fetchGeneration
        currentTask?.cancel()
        setLoading(true)
        trySource(index: 0, latitude: latitude, longitude: longitude,
                  generation: generation, errors: [])
    }

    /// 无坐标时只走 wttr.in 按 IP（先出天气，坐标源随后覆盖）
    private func fetchWeatherByIPOnly() {
        fetchGeneration += 1
        let generation = fetchGeneration
        currentTask?.cancel()
        setLoading(true)
        let sources = WeatherSource.allCases
        guard let ipIndex = sources.firstIndex(of: .wttrIP) else { return }
        trySource(index: ipIndex, latitude: nil, longitude: nil,
                  generation: generation, errors: [], ipOnly: true)
    }

    private func trySource(index: Int, latitude: Double?, longitude: Double?,
                           generation: Int, errors: [String],
                           ipOnly: Bool = false) {
        let sources = WeatherSource.allCases
        guard index < sources.count else {
            // 整轮全失败
            let summary = errors.joined(separator: "; ")
            logWeather("all sources failed: \(summary)")
            setLastError(summary)
            if ipOnly {
                // IP-only 失败不算整轮失败：等 GPS/IP 定位/上海兜底再查；
                // 若一直无坐标，5 分钟后重试 IP 模式
                if !hasData { setLoadFailed(true); setLoading(false) }
                retryWork?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.lastCoordinate == nil else { return }
                    self.fetchWeatherByIPOnly()
                }
                retryWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 300,
                                              execute: work)
            } else if let latitude, let longitude {
                handleFetchFailure(latitude: latitude, longitude: longitude)
            }
            return
        }
        let source = sources[index]
        guard let request = makeRequest(source: source,
                                        latitude: latitude,
                                        longitude: longitude) else {
            trySource(index: index + 1, latitude: latitude,
                      longitude: longitude, generation: generation,
                      errors: errors + ["\(source.rawValue): bad URL"],
                      ipOnly: ipOnly)
            return
        }
        let startedAt = Date()
        logWeather("trying \(source.rawValue)")
        currentTask?.cancel()
        currentTask = session.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self, generation == self.fetchGeneration else { return }
                let elapsed = String(format: "%.1fs",
                                     Date().timeIntervalSince(startedAt))
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                if let data, status == 200,
                   let result = self.parse(source: source, data: data) {
                    self.logWeather("\(source.rawValue) ok in \(elapsed) temp=\(result.temperature) code=\(result.code)")
                    self.handleFetchSuccess(result, source: source)
                    return
                }
                let reason: String
                if let error {
                    reason = "\(source.rawValue): \(error.localizedDescription)"
                } else if status != 200 {
                    reason = "\(source.rawValue): HTTP \(status)"
                } else {
                    reason = "\(source.rawValue): parse failed"
                }
                self.logWeather("\(reason) after \(elapsed)")
                self.setLastError(reason)
                if ipOnly {
                    self.trySource(index: sources.count, latitude: latitude,
                                   longitude: longitude,
                                   generation: generation,
                                   errors: errors + [reason], ipOnly: true)
                } else {
                    self.trySource(index: index + 1, latitude: latitude,
                                   longitude: longitude,
                                   generation: generation,
                                   errors: errors + [reason])
                }
            }
        }
        currentTask?.resume()
    }

    private func makeRequest(source: WeatherSource,
                             latitude: Double?,
                             longitude: Double?) -> URLRequest? {
        let urlString: String
        switch source {
        case .openMeteo:
            guard let latitude, let longitude else { return nil }
            urlString = String(
                format: "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=temperature_2m,weather_code&hourly=temperature_2m&forecast_days=2&timezone=auto",
                latitude, longitude)
        case .wttrCoords:
            guard let latitude, let longitude else { return nil }
            urlString = String(format: "https://wttr.in/%.4f,%.4f?format=j1",
                               latitude, longitude)
        case .metNo:
            guard let latitude, let longitude else { return nil }
            urlString = String(
                format: "https://api.met.no/weatherapi/locationforecast/2.0/compact?lat=%.4f&lon=%.4f",
                latitude, longitude)
        case .wttrIP:
            urlString = "https://wttr.in/?format=j1"
        }
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        // met.no 要求可识别的 User-Agent；wttr.in 对默认 UA 偶有限制
        request.setValue("Islet/2.4 (macOS desktop widget)",
                         forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func parse(source: WeatherSource, data: Data) -> NormalizedWeather? {
        switch source {
        case .openMeteo:
            guard let r = try? JSONDecoder().decode(OpenMeteoResponse.self,
                                                    from: data)
            else { return nil }
            return NormalizedWeather(
                temperature: r.current.temperature2m,
                code: r.current.weatherCode,
                hourly: WeatherStore.hourlyForecast(
                    temperatures: r.hourly?.temperature2m),
                city: nil, latitude: nil, longitude: nil)
        case .wttrCoords, .wttrIP:
            return parseWttr(data)
        case .metNo:
            return parseMetNo(data)
        }
    }

    private struct OpenMeteoResponse: Decodable {
        struct Current: Decodable {
            let temperature2m: Double
            let weatherCode: Int
            enum CodingKeys: String, CodingKey {
                case temperature2m = "temperature_2m"
                case weatherCode = "weather_code"
            }
        }
        struct Hourly: Decodable {
            let temperature2m: [Double]
            enum CodingKeys: String, CodingKey {
                case temperature2m = "temperature_2m"
            }
        }
        let current: Current
        let hourly: Hourly?
    }

    // wttr.in j1：current_condition / nearest_area / weather[].hourly[]
    private struct WttrResponse: Decodable {
        struct Value: Decodable { let value: String }
        struct Current: Decodable {
            let tempC: String
            let weatherCode: String
            enum CodingKeys: String, CodingKey {
                case tempC = "temp_C"
                case weatherCode
            }
        }
        struct Area: Decodable {
            let areaName: [Value]
            let latitude: String?
            let longitude: String?
        }
        struct Hourly: Decodable {
            let time: String // "0","300","600"... = 0:00,3:00,6:00
            let tempC: String
        }
        struct Day: Decodable { let hourly: [Hourly] }
        let currentCondition: [Current]
        let nearestArea: [Area]?
        let weather: [Day]?
        enum CodingKeys: String, CodingKey {
            case currentCondition = "current_condition"
            case nearestArea = "nearest_area"
            case weather
        }
    }

    private func parseWttr(_ data: Data) -> NormalizedWeather? {
        guard let r = try? JSONDecoder().decode(WttrResponse.self, from: data),
              let current = r.currentCondition.first,
              let temp = Double(current.tempC) else { return nil }
        // 未来 3 个时段：今天+明天逐 3 小时条目里取当前小时之后的前 3 个
        var hourly: [(Int, Int)] = []
        let nowHour = Calendar.current.component(.hour, from: Date())
        var entries: [(Int, Int, Bool)] = [] // (小时, 温度, 是否明天)
        for (dayIndex, day) in (r.weather ?? []).enumerated() {
            for entry in day.hourly {
                guard let raw = Int(entry.time),
                      let t = Double(entry.tempC) else { continue }
                entries.append((raw / 100, Int(t.rounded()), dayIndex > 0))
            }
        }
        for entry in entries where entry.2 || entry.0 > nowHour {
            hourly.append((entry.0, entry.1))
            if hourly.count == 3 { break }
        }
        let area = r.nearestArea?.first
        return NormalizedWeather(
            temperature: temp,
            code: WeatherStore.wmoCode(fromWttrCode: Int(current.weatherCode) ?? 116),
            hourly: hourly,
            city: area?.areaName.first?.value,
            latitude: area?.latitude.flatMap(Double.init),
            longitude: area?.longitude.flatMap(Double.init))
    }

    /// wttr.in (World Weather Online) 天气代码 → WMO 代码
    static func wmoCode(fromWttrCode code: Int) -> Int {
        switch code {
        case 113: return 0
        case 116: return 2
        case 119, 122: return 3
        case 143, 248, 260: return 45
        case 176, 263, 266: return 51
        case 185, 281, 284: return 56
        case 200, 386, 389, 392, 395: return 95
        case 227, 230, 317, 320, 323, 326, 368, 371: return 71
        case 329, 332: return 73
        case 335, 338: return 75
        case 350, 374, 377: return 77
        case 293, 296: return 61
        case 299, 302: return 63
        case 305, 308: return 65
        case 311, 314: return 66
        case 353: return 80
        case 356: return 81
        case 359: return 82
        case 362, 365: return 71
        default: return 2
        }
    }

    // met.no compact：properties.timeseries[].data
    private struct MetNoResponse: Decodable {
        struct Properties: Decodable {
            struct Entry: Decodable {
                struct DataBlock: Decodable {
                    struct Instant: Decodable {
                        struct Details: Decodable {
                            let airTemperature: Double
                            enum CodingKeys: String, CodingKey {
                                case airTemperature = "air_temperature"
                            }
                        }
                        let details: Details
                    }
                    struct NextHours: Decodable {
                        struct Summary: Decodable {
                            let symbolCode: String
                            enum CodingKeys: String, CodingKey {
                                case symbolCode = "symbol_code"
                            }
                        }
                        let summary: Summary
                    }
                    let instant: Instant
                    let next1Hours: NextHours?
                    let next6Hours: NextHours?
                    enum CodingKeys: String, CodingKey {
                        case instant
                        case next1Hours = "next_1_hours"
                        case next6Hours = "next_6_hours"
                    }
                }
                let time: String
                let data: DataBlock
            }
            let timeseries: [Entry]
        }
        let properties: Properties
    }

    private func parseMetNo(_ data: Data) -> NormalizedWeather? {
        guard let r = try? JSONDecoder().decode(MetNoResponse.self, from: data),
              let first = r.properties.timeseries.first else { return nil }
        let symbol = first.data.next1Hours?.summary.symbolCode
            ?? first.data.next6Hours?.summary.symbolCode ?? "cloudy"
        // 未来 3 个时段：timeseries 前段为逐小时，取 +3/+6/+9 条目
        var hourly: [(Int, Int)] = []
        let formatter = ISO8601DateFormatter()
        for offset in [3, 6, 9] {
            guard offset < r.properties.timeseries.count else { break }
            let entry = r.properties.timeseries[offset]
            let hour: Int
            if let date = formatter.date(from: entry.time) {
                hour = Calendar.current.component(.hour, from: date)
            } else {
                hour = (Calendar.current.component(.hour, from: Date())
                        + offset) % 24
            }
            hourly.append((hour,
                           Int(entry.data.instant.details.airTemperature.rounded())))
        }
        return NormalizedWeather(
            temperature: first.data.instant.details.airTemperature,
            code: WeatherStore.wmoCode(fromMetSymbol: symbol),
            hourly: hourly, city: nil, latitude: nil, longitude: nil)
    }

    /// met.no symbol_code（去掉 _day/_night/_polartwilight 后缀）→ WMO 代码
    static func wmoCode(fromMetSymbol symbol: String) -> Int {
        let base = symbol
            .replacingOccurrences(of: "_day", with: "")
            .replacingOccurrences(of: "_night", with: "")
            .replacingOccurrences(of: "_polartwilight", with: "")
        switch base {
        case "clearsky": return 0
        case "fair", "partlycloudy": return 2
        case "cloudy": return 3
        case "fog": return 45
        case "lightrain", "lightrainshowers": return 61
        case "rain", "rainshowers": return 63
        case "heavyrain", "heavyrainshowers": return 65
        case "lightsleet", "sleet", "heavysleet",
             "lightsleetshowers", "sleetshowers", "heavysleetshowers":
            return 71
        case "lightsnow", "lightsnowshowers": return 71
        case "snow", "snowshowers": return 73
        case "heavysnow", "heavysnowshowers": return 75
        case "lightrainandthunder", "rainandthunder",
             "heavyrainandthunder", "lightrainshowersandthunder",
             "rainshowersandthunder", "heavyrainshowersandthunder",
             "lightsleetandthunder", "sleetandthunder",
             "heavysleetandthunder", "lightsnowandthunder",
             "snowandthunder", "heavysnowandthunder",
             "lightssleetshowersandthunder", "sleetshowersandthunder",
             "heavysleetshowersandthunder", "lightssnowshowersandthunder",
             "snowshowersandthunder", "heavysnowshowersandthunder":
            return 95
        default: return 2
        }
    }

    private func handleFetchSuccess(_ result: NormalizedWeather,
                                    source: WeatherSource) {
        failureCount = 0
        retryWork?.cancel()
        setLoadFailed(false)
        setLoading(false)
        if lastSourceText != source.rawValue {
            lastSourceText = source.rawValue
        }
        if !lastErrorText.isEmpty { lastErrorText = "" }
        let (symbol, _) = WeatherStore.describe(code: result.code)
        let temp = "\(Int(result.temperature.rounded()))°"
        if temperatureText != temp { temperatureText = temp }
        if conditionCode != result.code { conditionCode = result.code }
        if symbolName != symbol { symbolName = symbol }
        if hourlyForecast.map({ "\($0.0)-\($0.1)" })
            != result.hourly.map({ "\($0.0)-\($0.1)" }) {
            hourlyForecast = result.hourly
        }
        // wttr 按 IP 时顺带拿到城市与坐标：城市直接显示，
        // 坐标仅在尚无更高优先级坐标时记为缓存级（rank 1）
        if let city = result.city, !city.isEmpty, coordinateRank < 3 {
            if cityText != city { cityText = city }
            if isFallbackCity { isFallbackCity = false }
        }
        if lastCoordinate == nil,
           let lat = result.latitude, let lon = result.longitude {
            lastCoordinate = CLLocationCoordinate2D(latitude: lat,
                                                    longitude: lon)
            coordinateRank = max(coordinateRank, 1)
        }
        saveCache()
        scheduleRefresh(after: 1800) // 成功后恢复 30 分钟刷新
    }

    private func handleFetchFailure(latitude: Double, longitude: Double) {
        failureCount += 1
        // 整轮四源全失败后指数退避重试（2/5/12 秒），之后每 5 分钟
        let delays: [TimeInterval] = [2, 5, 12]
        let delay = failureCount <= delays.count
            ? delays[failureCount - 1] : 300
        if failureCount > delays.count, !hasData {
            setLoadFailed(true)
            setLoading(false)
        }
        retryWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let coordinate = self.lastCoordinate
                ?? CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            self.fetchWeather(latitude: coordinate.latitude,
                              longitude: coordinate.longitude)
        }
        retryWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func scheduleRefresh(after interval: TimeInterval) {
        refreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if let coordinate = self.lastCoordinate {
                self.fetchWeather(latitude: coordinate.latitude,
                                  longitude: coordinate.longitude)
            } else {
                self.fetchWeatherByIPOnly()
            }
        }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: work)
    }

    // 同值不发布，避免整栏无谓重绘（v1.9 闪烁修复的延续）
    private func setLoading(_ value: Bool) {
        if isLoading != value { isLoading = value }
    }

    private func setLoadFailed(_ value: Bool) {
        if loadFailed != value { loadFailed = value }
    }

    private func setLocationDenied(_ value: Bool) {
        if locationDenied != value { locationDenied = value }
    }

    /// 从逐小时温度里取未来 3 个时段（每 3 小时一个）
    static func hourlyForecast(temperatures: [Double]?) -> [(Int, Int)] {
        guard let temperatures = temperatures, !temperatures.isEmpty else { return [] }
        let hour = Calendar.current.component(.hour, from: Date())
        var parts: [(Int, Int)] = []
        for step in 1...3 {
            let index = hour + step * 3
            guard index < temperatures.count else { break }
            parts.append((index % 24, Int(temperatures[index].rounded())))
        }
        return parts
    }

    /// WMO 天气代码 → SF Symbol + 当前语言的状况词
    static func describe(code: Int) -> (String, String) {
        let lang = L10n.shared
        switch code {
        case 0: return ("sun.max.fill", lang.t("晴", "Clear"))
        case 1, 2: return ("cloud.sun.fill", lang.t("多云", "Partly Cloudy"))
        case 3: return ("cloud.fill", lang.t("阴", "Overcast"))
        case 45, 48: return ("cloud.fog.fill", lang.t("雾", "Fog"))
        case 51, 53, 55, 56, 57: return ("cloud.drizzle.fill", lang.t("毛毛雨", "Drizzle"))
        case 61, 63, 65, 66, 67, 80, 81, 82: return ("cloud.rain.fill", lang.t("雨", "Rain"))
        case 71, 73, 75, 77, 85, 86: return ("cloud.snow.fill", lang.t("雪", "Snow"))
        case 95, 96, 99: return ("cloud.bolt.rain.fill", lang.t("雷阵雨", "Thunderstorms"))
        default: return ("cloud.sun.fill", lang.t("多云", "Partly Cloudy"))
        }
    }
}

// MARK: - 播客（iTunes 中国区热门播客）

struct Podcast: Identifiable {
    let id: String
    let title: String
    let artist: String
    let imageURL: URL?
    let linkURL: URL?
}

final class PodcastStore: ObservableObject {
    static let shared = PodcastStore()

    @Published var podcasts: [Podcast] = []
    @Published var index: Int = 0
    private var started = false

    var current: Podcast? {
        guard !podcasts.isEmpty else { return nil }
        return podcasts[min(index, podcasts.count - 1)]
    }

    func start() {
        guard !started else { return }
        started = true
        guard let url = URL(string: "https://itunes.apple.com/cn/rss/toppodcasts/limit=10/json")
        else { return }
        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data = data,
                  let response = try? JSONDecoder().decode(ITunesFeedResponse.self, from: data)
            else { return }
            let list = response.feed.entry.map { entry in
                Podcast(
                    id: entry.id.label,
                    title: entry.name.label,
                    artist: entry.artist.label,
                    imageURL: entry.image.last.flatMap { URL(string: $0.label) },
                    linkURL: entry.link.flatMap { URL(string: $0.attributes.href) }
                )
            }
            DispatchQueue.main.async {
                self?.podcasts = list
                self?.index = 0
            }
        }.resume()
    }

    func next() {
        guard !podcasts.isEmpty else { return }
        index = (index + 1) % podcasts.count
    }

    func openCurrent() {
        if let link = current?.linkURL {
            // podcasts.apple.com 链接在 Mac 上会由「播客」App 打开，没有则进浏览器
            NSWorkspace.shared.open(link)
        } else if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.podcasts") {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, _ in }
        }
    }

    private struct ITunesFeedResponse: Decodable {
        struct Feed: Decodable {
            let entry: [Entry]
        }
        struct Entry: Decodable {
            struct Label: Decodable { let label: String }
            struct Link: Decodable {
                struct Attributes: Decodable { let href: String }
                let attributes: Attributes
            }
            let name: Label
            let artist: Label
            let image: [Label]
            let link: Link?
            let id: Label
            enum CodingKeys: String, CodingKey {
                case name = "im:name"
                case artist = "im:artist"
                case image = "im:image"
                case link
                case id
            }
        }
        let feed: Feed
    }
}

// MARK: - 手记（系统「手记」App）

enum SystemJournal {
    /// 直接打开苹果系统「手记」App（Journal）
    static func open() {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        if let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "com.apple.Journal") {
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
            return
        }
        let candidates = ["/System/Applications/Journal.app",
                          "/Applications/Journal.app"]
        if let path = candidates.first(where: {
            FileManager.default.fileExists(atPath: $0)
        }) {
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: path), configuration: config) { _, _ in }
            return
        }
        // 最后回退：按名称打开「手记」，再不行打开备忘录
        if NSWorkspace.shared.launchApplication("手记") { return }
        _ = NSWorkspace.shared.launchApplication("备忘录")
    }
}

// MARK: - 天气（系统「天气」App）

enum SystemWeather {
    /// 直接打开苹果系统「天气」App（Weather）
    static func open() {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        if let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "com.apple.weather") {
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, _ in }
            return
        }
        let candidates = ["/System/Applications/Weather.app",
                          "/Applications/Weather.app"]
        if let path = candidates.first(where: {
            FileManager.default.fileExists(atPath: $0)
        }) {
            NSWorkspace.shared.openApplication(
                at: URL(fileURLWithPath: path), configuration: config) { _, _ in }
            return
        }
        _ = NSWorkspace.shared.launchApplication("天气")
    }
}

// MARK: - 玻璃背景：深色透明玻璃，绝不白底
//
// 统一采用深色玻璃（hudWindow 模糊 + 黑色低不透明度叠色），
// 根视图注入 .colorScheme = .dark，语义色自动变白字，
// 在任何壁纸上都像 Tahoe 桌面组件一样融进去。

struct VisualEffectBlur: NSViewRepresentable {
    /// 玻璃层不透明度（竖栏透明度设置实时驱动；默认 1 = 原外观）
    var alpha: Double = 1.0
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.alphaValue = CGFloat(alpha)
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        // 固定 active：窗口激活状态变化时玻璃材质不闪
        if nsView.state != .active { nsView.state = .active }
        // 透明度滑杆拖动时实时跟随（值没变不写，避免无谓重绘）
        if abs(nsView.alphaValue - CGFloat(alpha)) > 0.001 {
            nsView.alphaValue = CGFloat(alpha)
        }
    }
}

struct GlassBackground: View {
    /// 整体不透明度（0.30–1.0）：模糊层 alpha 与黑色叠色同步缩放，
    /// 1.0 为默认外观；竖栏传入 store.railOpacity 实时预览，
    /// 弹出小面板保持默认 1.0 不受影响
    var opacity: Double = 1.0
    var body: some View {
        ZStack {
            VisualEffectBlur(alpha: opacity)
            LinearGradient(
                colors: [Color.black.opacity(0.26 * opacity),
                         Color.black.opacity(0.16 * opacity)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

/// 玻璃描边：1px 高光，上亮下淡
struct GlassStroke: ViewModifier {
    let cornerRadius: CGFloat
    func body(content: Content) -> some View {
        content.overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(
                    LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.12)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
        )
    }
}

extension View {
    func glassStroke(cornerRadius: CGFloat) -> some View {
        modifier(GlassStroke(cornerRadius: cornerRadius))
    }
}

// MARK: - 竖栏按钮

struct RailAppButton: View {
    let item: AppItem
    let size: CGFloat
    @EnvironmentObject var store: Store
    @ObservedObject var lang = L10n.shared
    @StateObject private var hover = BoolState()

    /// 图标缓存：整栏重绘时不再反复向系统取图/改共享 NSImage 尺寸，
    /// 这是鼠标经过时图标闪烁的主要来源之一
    private static var iconCache: [String: NSImage] = [:]
    private var icon: NSImage {
        if let cached = Self.iconCache[item.path] { return cached }
        let image = NSWorkspace.shared.icon(forFile: item.path)
            .copy() as? NSImage ?? NSWorkspace.shared.icon(forFile: item.path)
        image.size = NSSize(width: 96, height: 96)
        Self.iconCache[item.path] = image
        return image
    }

    var body: some View {
        Button {
            store.launch(item)
        } label: {
            Image(nsImage: icon)
                .resizable()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
                .shadow(color: .black.opacity(0.30), radius: 6, y: 3)
                .scaleEffect(hover.value ? 1.06 : 1.0)
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovering in
            hover.set(hovering)
            // 名称胶囊由竖栏根视图 overlay 显示，绝不改窗口尺寸；
            // 离开延迟清除防相邻图标间胶囊闪烁
            if hovering {
                store.setHoveredApp(item)
            } else if store.hoveredApp?.path == item.path {
                store.setHoveredApp(nil)
            }
        }
        .animation(.easeOut(duration: 0.15), value: hover.value)
        .contextMenu {
            Button(lang.t("打开", "Open")) { store.launch(item) }
            if store.isSmart(item) {
                Button(lang.t("固定此应用", "Pin This App")) { store.pin(item) }
            }
            Button(lang.t("添加应用…", "Add App…")) { store.addViaPanel() }
            Button(lang.t("从竖栏移除", "Remove from Rail"), role: .destructive) {
                store.remove(item)
            }
        }
        .help(store.isSmart(item)
              ? "\(lang.appDisplayName(item.name))\(lang.t("（常用）", " (Frequent)"))"
              : lang.appDisplayName(item.name))
    }
}

struct RailFunctionButton: View {
    let symbol: String
    /// 按钮下方常显的文字标签（专注/呼吸/播客/手记）
    let label: String
    /// 悬停提示（可带剩余时间等附加信息），默认同 label
    var helpText: String? = nil
    var active: Bool = false
    var showDot: Bool = false
    let action: () -> Void

    @StateObject private var hover = BoolState()

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(
                        Circle().fill(Color.white.opacity(active ? 0.22 : (hover.value ? 0.16 : 0.09)))
                    )
                    .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                    .overlay(alignment: .topTrailing) {
                        if showDot {
                            Circle()
                                .fill(Design.teal)
                                .frame(width: 8, height: 8)
                                .offset(x: 1, y: -1)
                        }
                    }
                    .scaleEffect(hover.value ? 1.06 : 1.0)
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(active ? .white : Color.white.opacity(0.75))
            }
            .frame(width: 48)
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovering in
            hover.set(hovering)
        }
        .animation(.easeOut(duration: 0.15), value: hover.value)
        .help(helpText ?? label)
    }
}

// MARK: - 桌面整理（隐藏 / 显示桌面文件图标）

/// 「整理」开关：读写 Finder 偏好 com.apple.finder 的 CreateDesktop。
/// 隐藏桌面文件 = CreateDesktop false 后重启 Finder；再点恢复 true。
/// 状态持久化，启动时与系统实际值同步（用户在别处改过也能对上）。
final class DesktopTidy: ObservableObject {
    static let shared = DesktopTidy()

    /// 桌面文件当前是否被隐藏
    @Published var desktopHidden: Bool = false {
        didSet {
            UserDefaults.standard.set(desktopHidden, forKey: hiddenKey)
        }
    }

    private let hiddenKey = "deskIsland.desktopHidden"

    private init() {
        // 先读自己持久化的状态，再与 Finder 实际偏好同步（以系统为准）
        desktopHidden = UserDefaults.standard.bool(forKey: hiddenKey)
        syncFromSystem()
    }

    /// 与系统实际值同步：CreateDesktop 缺失或为 true = 显示桌面文件
    func syncFromSystem() {
        let value = CFPreferencesCopyAppValue(
            "CreateDesktop" as CFString,
            "com.apple.finder" as CFString)
        if let number = value as? NSNumber {
            desktopHidden = !number.boolValue
        } else {
            desktopHidden = false
        }
    }

    /// 点一下隐藏桌面文件，再点恢复
    func toggle() {
        let hide = !desktopHidden
        desktopHidden = hide
        // defaults 写偏好 + 重启 Finder 生效；放后台队列不卡界面
        DispatchQueue.global(qos: .userInitiated).async {
            let write = Process()
            write.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            write.arguments = ["write", "com.apple.finder", "CreateDesktop",
                               "-bool", hide ? "false" : "true"]
            try? write.run()
            write.waitUntilExit()
            let kill = Process()
            kill.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            kill.arguments = ["Finder"]
            try? kill.run()
            kill.waitUntilExit()
        }
    }
}

// MARK: - 一键归档桌面文件（按类型分文件夹，可撤销）

/// 一次归档的单条移动记录（源 -> 目标），持久化供撤销
struct ArchiveMove: Codable {
    var source: String
    var destination: String
}

/// 「一键归档」：扫描 ~/Desktop 顶层散文件（不含文件夹、隐藏文件、
/// 归档目标文件夹本身），按类型移入 ~/Desktop/浮岛整理/ 子文件夹。
/// 重名自动加序号不覆盖；移动清单持久化，「撤销归档」按清单移回原位。
/// 首次访问桌面文件夹可能触发系统权限弹窗，属正常。
final class DesktopArchiver: ObservableObject {
    static let shared = DesktopArchiver()

    /// 是否有可撤销的归档清单
    @Published var canUndo: Bool = false
    /// 上次归档/撤销的结果提示（显示在整理按钮 tooltip 与通知里）
    @Published var lastMessage: String = ""

    private let manifestKey = "deskIsland.archiveManifest.v1"
    private var manifest: [ArchiveMove] = [] {
        didSet {
            canUndo = !manifest.isEmpty
            if let data = try? JSONEncoder().encode(manifest) {
                UserDefaults.standard.set(data, forKey: manifestKey)
            }
        }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: manifestKey),
           let decoded = try? JSONDecoder().decode([ArchiveMove].self,
                                                    from: data) {
            manifest = decoded
            canUndo = !decoded.isEmpty
        }
    }

    private var desktopURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop", isDirectory: true)
    }

    /// 按扩展名分类（截图优先于图片）；返回子文件夹名
    private func category(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        let name = url.lastPathComponent
        let imageExts: Set<String> = ["png", "jpg", "jpeg", "gif",
                                      "heic", "webp", "svg"]
        if imageExts.contains(ext),
           name.contains("截屏") || name.contains("屏幕快照")
            || name.lowercased().contains("screenshot") {
            return "截图"
        }
        switch ext {
        case "png", "jpg", "jpeg", "gif", "heic", "webp", "svg":
            return "图片"
        case "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx",
             "txt", "md":
            return "文档"
        case "dmg", "pkg", "zip", "rar", "7z":
            return "安装包"
        case "mp3", "wav", "m4a", "mp4", "mov":
            return "音视频"
        default:
            return "其他"
        }
    }

    /// 目标重名时自动加序号：文件.pdf -> 文件 (2).pdf，不覆盖
    private func uniqueDestination(in folder: URL, fileName: String) -> URL {
        let fm = FileManager.default
        var candidate = folder.appendingPathComponent(fileName)
        guard fm.fileExists(atPath: candidate.path) else { return candidate }
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var index = 2
        repeat {
            let name = ext.isEmpty ? "\(base) (\(index))"
                                   : "\(base) (\(index)).\(ext)"
            candidate = folder.appendingPathComponent(name)
            index += 1
        } while fm.fileExists(atPath: candidate.path)
        return candidate
    }

    /// 一键归档桌面散文件；已有未撤销清单时新移动追加进清单
    func archiveDesktop() {
        let fm = FileManager.default
        let desktop = desktopURL
        let archiveRoot = desktop.appendingPathComponent("浮岛整理",
                                                         isDirectory: true)
        guard let entries = try? fm.contentsOfDirectory(
            at: desktop,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]) else {
            notify(L10n.shared.t("无法读取桌面文件夹",
                                 "Couldn't read the Desktop folder"))
            return
        }
        var moves: [ArchiveMove] = []
        for url in entries {
            // 只收顶层散文件：跳过文件夹（含浮岛整理本身）与隐藏文件
            if url.lastPathComponent.hasPrefix(".") { continue }
            let isDirectory = (try? url.resourceValues(
                forKeys: [.isDirectoryKey]))?.isDirectory ?? false
            if isDirectory { continue }
            let folder = archiveRoot.appendingPathComponent(
                category(for: url), isDirectory: true)
            do {
                try fm.createDirectory(at: folder,
                                       withIntermediateDirectories: true)
                let destination = uniqueDestination(
                    in: folder, fileName: url.lastPathComponent)
                try fm.moveItem(at: url, to: destination)
                moves.append(ArchiveMove(source: url.path,
                                         destination: destination.path))
            } catch {
                continue
            }
        }
        if moves.isEmpty {
            notify(L10n.shared.t("桌面没有需要归档的散文件",
                                 "No loose files on the Desktop to archive"))
            return
        }
        manifest.append(contentsOf: moves)
        notify(L10n.shared.t(
            "已归档 \(moves.count) 个文件到「浮岛整理」，右键整理可撤销",
            "Archived \(moves.count) files into 浮岛整理 — right-click Tidy to undo"))
    }

    /// 撤销归档：按清单移回桌面原位；目标已不存在或原位被占则跳过并提示，
    /// 撤销后清单清空
    func undoArchive() {
        let fm = FileManager.default
        guard !manifest.isEmpty else { return }
        var restored = 0
        var skipped = 0
        for move in manifest.reversed() {
            guard fm.fileExists(atPath: move.destination),
                  !fm.fileExists(atPath: move.source) else {
                skipped += 1
                continue
            }
            do {
                try fm.moveItem(atPath: move.destination,
                                toPath: move.source)
                restored += 1
            } catch {
                skipped += 1
            }
        }
        manifest = []
        if skipped > 0 {
            notify(L10n.shared.t(
                "已移回 \(restored) 个文件，\(skipped) 个跳过（已不存在或原位被占）",
                "Restored \(restored) files, skipped \(skipped) (missing or original spot taken)"))
        } else {
            notify(L10n.shared.t("已移回 \(restored) 个文件到桌面",
                                 "Restored \(restored) files to the Desktop"))
        }
    }

    /// 结果提示：记下文案（tooltip 可见）并弹系统通知
    private func notify(_ message: String) {
        lastMessage = message
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let content = UNMutableNotificationContent()
        content.title = L10n.shared.t("浮岛整理", "Islet Tidy")
        content.body = message
        let request = UNNotificationRequest(
            identifier: "deskIsland.tidy.archive",
            content: content, trigger: nil)
        center.add(request) { _ in }
    }
}


// MARK: - 天气区点击层（AppKit 直接捕获左右键）
//
// v2.4 右键被抢根源（Gene 实测）：竖栏根视图挂了整栏
// .contextMenu「添加应用…」，SwiftUI 在 hosting 层先拦截右键，
// 本覆盖层根本收不到 rightMouseDown，弹的永远是添加应用。
// 修法：去掉整栏 contextMenu，添加应用只挂应用网格区；
// 天气覆盖层再加 hitTest/acceptsFirstMouse/menu(for:) 三重保险。
// v2.2 右键失效根源判断：竖栏是 .borderless + .nonactivatingPanel、
// 位于桌面图标层之上的无边框面板，SwiftUI 的 .contextMenu 在这种
// 非激活窗口里不可靠（菜单不弹/被 Button 吞掉），Gene 实测右键
// 刷新无反应。修法：不用 SwiftUI Button/contextMenu，改 NSView
// 覆盖层直接收 mouseDown / rightMouseDown，右键用 NSMenu.popUp
// 手动弹菜单——AppKit 原生路径，在 nonactivating 面板里也可靠。

final class WeatherClickNSView: NSView {
    var onLeftClick: (() -> Void)?
    var menuItems: [(title: String, action: () -> Void)] = []

    // 非激活面板里第一次点击也要送达本视图，不被窗口激活吞掉
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // 命中测试明确返回自己：天气区内任何位置（图标/文字/空白）
    // 的左右键都归本层，不穿透到下面的 SwiftUI 视图
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard superview != nil else { return super.hitTest(point) }
        let local = convert(point, from: superview)
        return bounds.contains(local) ? self : nil
    }

    // AppKit 右键菜单的另一条原生路径：万一 rightMouseDown 被
    // 上层拦截，系统向命中视图要 menu 时也返回刷新菜单
    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (index, item) in menuItems.enumerated() {
            let menuItem = NSMenuItem(title: item.title,
                                      action: #selector(menuItemClicked(_:)),
                                      keyEquivalent: "")
            menuItem.target = self
            menuItem.tag = index
            menu.addItem(menuItem)
        }
        return menu
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            showMenu(with: event)
        } else {
            onLeftClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        showMenu(with: event)
    }

    private func showMenu(with event: NSEvent) {
        let menu = NSMenu()
        for (index, item) in menuItems.enumerated() {
            let menuItem = NSMenuItem(title: item.title,
                                      action: #selector(menuItemClicked(_:)),
                                      keyEquivalent: "")
            menuItem.target = self
            menuItem.tag = index
            menu.addItem(menuItem)
        }
        let location = convert(event.locationInWindow, from: nil)
        menu.popUp(positioning: nil, at: location, in: self)
    }

    @objc private func menuItemClicked(_ sender: NSMenuItem) {
        guard menuItems.indices.contains(sender.tag) else { return }
        menuItems[sender.tag].action()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

struct WeatherClickOverlay: NSViewRepresentable {
    var toolTip: String
    var onLeftClick: () -> Void
    var menuItems: [(title: String, action: () -> Void)]

    func makeNSView(context: Context) -> WeatherClickNSView {
        let view = WeatherClickNSView()
        update(view)
        return view
    }

    func updateNSView(_ nsView: WeatherClickNSView, context: Context) {
        update(nsView)
    }

    private func update(_ view: WeatherClickNSView) {
        view.onLeftClick = onLeftClick
        view.menuItems = menuItems
        if view.toolTip != toolTip { view.toolTip = toolTip }
    }
}

// MARK: - 侧边玻璃竖栏

struct RailView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var weather = WeatherStore.shared
    @ObservedObject var focus = FocusModel.shared
    @ObservedObject var tidy = DesktopTidy.shared
    @ObservedObject var archiver = DesktopArchiver.shared
    @ObservedObject var countdown = CountdownModel.shared
    @ObservedObject var lang = L10n.shared
    @StateObject private var dropBox = BoolState()

    /// 实际行数按已填充应用数计算：行数 = ceil(填充数 / 2)，最多 7 行。
    /// 未排满 14 个时空位不占行，这些行铺满两条白线之间全高均布
    /// （如 10 个 = 5 行铺满，不再上挤下空）；0 个时保留 1 行空槽。
    private var appRows: Int {
        let filled = store.displayItems.count
        return min(Design.appMaxRowCount, max(1, (filled + 1) / 2))
    }

    /// 两条白线之间区域高度 = 竖栏总高 - 固定区（无倒计时 255 / 有 319）。
    /// 理想状态竖栏 563（有倒计时 627）→ 区域 308 不变，倒计时区是
    /// 额外增加的高度，网格均布不受影响；屏幕较矮竖栏被压缩时区域
    /// 等量缩小，其余各段高度不变，网格 frame 高度严格等于该区域
    /// （不设下限截断，否则各段之和会超过竖栏高、VStack 被迫压缩
    /// 造成行距不均）。
    private var appGridHeight: CGFloat {
        max(0, store.railHeight
            - Design.railFixedHeight(hasCountdown: countdown.hasCountdown))
    }

    /// 每行槽高 = 区域高 / 实际行数（10 个：308/5 = 61.6；
    /// 14 个：308/7 = 44），各行等高、图标槽内垂直居中，
    /// 第一行/最后一行中心距白线均为槽高/2，行距处处相等
    private var appSlotHeight: CGFloat {
        appGridHeight / CGFloat(appRows)
    }

    /// 应用图标尺寸随槽高自适应：上限 40、下限 28。
    /// 行少槽高大时靠行距拉开，图标不无限放大（10 个时槽高 61.6 → 图标 40）；
    /// 屏幕极矮槽高不足时再按槽高封顶，避免图标溢出槽位
    private var appIconSize: CGFloat {
        min(40, max(28, appSlotHeight - 8), max(20, appSlotHeight - 4))
    }

    /// 每列槽宽固定 43：两列共 86，竖栏宽 116，左右各留 15 对称居中；
    /// 图标缩小时列中心位置不变
    private var appCellWidth: CGFloat { 43 }

    /// 已填充应用按每行两个分组（前 2 智能位 + 手动应用，最多 14 个）；
    /// 奇数个时最后一行第二格补透明空位保持双列对齐，空位不额外占行
    private var appSlotRows: [[AppItem?]] {
        var slots: [AppItem?] = store.displayItems.map { Optional($0) }
        if slots.isEmpty { slots = [nil, nil] }
        if slots.count % 2 == 1 { slots.append(nil) }
        return stride(from: 0, to: slots.count, by: 2).map { start in
            Array(slots[start..<min(start + 2, slots.count)])
        }
    }

    /// 天气区 tooltip：未来时段 + 点击行为；定位被拒时提示去系统设置开启
    private var weatherHelpText: String {
        var parts: [String] = []
        if !weather.hourlyText.isEmpty {
            parts.append(lang.t("未来时段 \(weather.hourlyText)",
                                "Later: \(weather.hourlyText)"))
        }
        parts.append(weather.hasData
                     ? lang.t("点击打开系统天气", "Click to open Weather")
                     : lang.t("点击重试", "Click to retry"))
        if weather.locationDenied {
            parts.append(lang.t("定位未开启，可在系统设置中允许浮岛定位",
                                "Location is off — allow it for Islet in System Settings"))
        }
        if !weather.lastErrorText.isEmpty {
            parts.append(lang.t("最近失败：\(weather.lastErrorText)",
                                "Last error: \(weather.lastErrorText)"))
        }
        return parts.joined(separator: " · ")
    }

    /// 倒计时大号天数行：还剩「128 天」/「就是今天」/「已过 3 天」，
    /// 数字大号等宽、单位小字，单行不换行
    @ViewBuilder
    private func countdownHeadline(days: Int) -> some View {
        if days == 0 {
            Text(lang.t("就是今天", "Today!"))
                .font(.system(size: 21, weight: .bold))
                .foregroundStyle(Design.teal)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if days < 0, lang.isChinese {
                    Text("已过")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Text("\(abs(days))")
                    .font(.system(size: 27, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(lang.t("天",
                            days < 0
                                ? (abs(days) == 1 ? "day ago" : "days ago")
                                : (days == 1 ? "day" : "days")))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部只显示城市 + 温度 + 天气状况（不要时间）。
            // 有数据（含缓存）：点击打开系统天气；无数据加载中：小菊花；
            // 无数据且重试耗尽：「天气暂不可用 · 点击重试」，
            // 点击触发立即重试。右键可刷新天气 / 打开系统天气。
            ZStack {
                Group {
                    if weather.hasData {
                        HStack(spacing: 8) {
                            Image(systemName: weather.symbolName)
                                .font(.system(size: 20))
                                .foregroundStyle(.white)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(weather.displayCityText.isEmpty
                                     ? weather.temperatureText
                                     : "\(weather.displayCityText) \(weather.temperatureText)")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Text(weather.isLoading
                                     ? lang.t("刷新中…", "Refreshing…")
                                     : weather.conditionText)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    } else if weather.loadFailed {
                        HStack(spacing: 8) {
                            Image(systemName: "cloud.slash")
                                .font(.system(size: 18))
                                .foregroundStyle(.white)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(lang.t("天气暂不可用", "Weather unavailable"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                // 失败小字显示最近失败原因（源名+错误），
                                // 完整原因在 tooltip 与诊断日志里
                                Text(weather.lastErrorText.isEmpty
                                     ? lang.t("点击重试", "Click to retry")
                                     : weather.lastErrorText)
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .padding(.horizontal, 6)
                    } else {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                            Text(lang.t("天气加载中", "Loading weather"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(width: Design.railWidth, height: Design.weatherHeight)
                // 内容在覆盖区内下移：顶部内边距与线前间距也归天气区
                .offset(y: (Design.railTopPadding - Design.hairlineOuterGap) / 2)
                // AppKit 点击层（ZStack 最上层）：左键有数据开系统
                // 天气/无数据重试，右键只弹刷新菜单，绝不弹添加应用
                WeatherClickOverlay(
                    toolTip: weatherHelpText,
                    onLeftClick: {
                        if weather.hasData {
                            SystemWeather.open()
                        } else {
                            weather.refreshNow()
                        }
                    },
                    menuItems: [
                        (lang.t("刷新天气（重新定位+联网）",
                                "Refresh Weather (Relocate + Reconnect)"),
                         { weather.refreshNow() }),
                        (lang.t("打开系统天气", "Open Weather App"),
                         { SystemWeather.open() })
                    ]
                )
                // 覆盖整个天气区：顶部内边距 + 天气内容 + 线前间距，
                // 区内任意位置右键都是刷新菜单
                .frame(width: Design.railWidth,
                       height: Design.railTopPadding + Design.weatherHeight
                           + Design.hairlineOuterGap)
            }
            // 第一条白线：上方间距已含在天气区高度内，线下方紧贴网格，
            // 保证第一行中心距线恰为槽高/2
            Hairline(width: 76)

            // 应用双列严格均布于两条白线之间（未排满也铺满全高）：
            // 网格 frame 高度 = 两线之间区域高（理想 308），
            // 行数 = ceil(已填充数/2)，每行 frame 高度 = 区域高/行数，
            // spacing 为 0，图标在槽内垂直居中 → 行中心距处处相等、
            // 首尾行中心距白线均为槽高/2。空位不占行（添加走拖放 /
            // 右键 / 菜单栏）。不用 LazyVGrid / maxHeight:.infinity
            // 等自适应高度，避免收缩顶对齐。
            VStack(spacing: 0) {
                ForEach(Array(appSlotRows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 0) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, slot in
                            Group {
                                if let item = slot {
                                    RailAppButton(item: item, size: appIconSize)
                                } else {
                                    Color.clear
                                }
                            }
                            .frame(width: appCellWidth, height: appSlotHeight)
                        }
                    }
                    .frame(width: Design.railWidth, height: appSlotHeight)
                }
            }
            .frame(width: Design.railWidth, height: appGridHeight)
            .contentShape(Rectangle())
            // 添加应用右键只挂应用网格区（空位/网格空白）；图标自身
            // 的右键菜单（打开/固定/添加/移除）为内层菜单优先弹出。
            // 绝不能再挂到竖栏根视图——整栏菜单会抢走天气区右键
            .contextMenu {
                Button(lang.t("添加应用…", "Add App…")) { store.addViaPanel() }
            }

            // 第二条白线：间距只加在线的下方（功能区侧），线上方紧贴网格，
            // 保证最后一行中心距线恰为槽高/2
            Hairline(width: 76).padding(.bottom, Design.hairlineOuterGap)

            // 功能区双列 2×3：专注/呼吸/播客/手记/整理/设置，图标 + 文字标签常显
            // 每钮高约 52（圆 36 + 间距 3 + 标签 13），3 行 + 2×6 行距 = 168
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    RailFunctionButton(
                        symbol: "timer",
                        label: lang.t("专注", "Focus"),
                        helpText: focus.isRunning
                            ? lang.t("专注 · 还剩 \(focus.remainingText)",
                                     "Focus · \(focus.remainingText) left")
                            : lang.t("专注", "Focus"),
                        active: focus.barVisible,
                        showDot: focus.isRunning
                    ) { focus.toggleBar() }

                    RailFunctionButton(
                        symbol: "wind",
                        label: lang.t("呼吸", "Breathe"),
                        active: store.popover == .breathing
                    ) { store.togglePopover(.breathing) }
                }
                HStack(spacing: 8) {
                    RailFunctionButton(
                        symbol: "antenna.radiowaves.left.and.right",
                        label: lang.t("播客", "Podcasts"),
                        active: store.popover == .podcast
                    ) { store.togglePopover(.podcast) }

                    RailFunctionButton(
                        symbol: "pencil",
                        label: lang.t("手记", "Journal"),
                        helpText: lang.t("打开系统手记", "Open Journal")
                    ) { SystemJournal.open() }
                }
                HStack(spacing: 8) {
                    RailFunctionButton(
                        symbol: tidy.desktopHidden ? "eye.slash" : "eye",
                        label: lang.t("整理", "Tidy"),
                        helpText: archiver.lastMessage.isEmpty
                            ? (tidy.desktopHidden
                               ? lang.t("桌面文件已隐藏，点击显示 · 右键归档",
                                        "Desktop files hidden — click to show · right-click to archive")
                               : lang.t("隐藏桌面文件 · 右键一键归档",
                                        "Hide desktop files · right-click to archive"))
                            : archiver.lastMessage,
                        active: tidy.desktopHidden,
                        showDot: tidy.desktopHidden
                    ) { tidy.toggle() }
                    .contextMenu {
                        Button(lang.t("一键归档桌面文件",
                                      "Archive Desktop Files")) {
                            archiver.archiveDesktop()
                        }
                        Button(lang.t("撤销归档", "Undo Archive")) {
                            archiver.undoArchive()
                        }
                        .disabled(!archiver.canUndo)
                        Divider()
                        Button(tidy.desktopHidden
                               ? lang.t("显示桌面文件", "Show Desktop Files")
                               : lang.t("隐藏桌面文件", "Hide Desktop Files")) {
                            tidy.toggle()
                        }
                    }

                    RailFunctionButton(
                        symbol: "gearshape",
                        label: lang.t("设置", "Settings"),
                        helpText: lang.t("专注与外观设置", "Focus & appearance settings"),
                        active: focus.settingsVisible
                    ) {
                        if !focus.settingsVisible { countdown.syncDraft() }
                        focus.settingsVisible.toggle()
                    }
                }
            }
            .frame(height: Design.functionAreaHeight)

            // 按天倒计时（可选）：添加后显示在功能区下方——发丝线 +
            // 大号天数 + 项目名小字；未添加时整段不出现、不预留高度。
            // 点击打开设置编辑/删除。
            if let item = countdown.item, let days = countdown.daysRemaining {
                Hairline(width: 76).padding(.top, Design.hairlineOuterGap)
                Button {
                    countdown.syncDraft()
                    SettingsNavModel.shared.category = .countdown
                    focus.settingsVisible = true
                } label: {
                    VStack(spacing: 2) {
                        countdownHeadline(days: days)
                        Text(item.name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.horizontal, 10)
                    }
                    .frame(width: Design.railWidth,
                           height: Design.countdownContentHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(lang.t("编辑倒计时", "Edit Countdown"))
            }

            Color.clear.frame(height: Design.railBottomPadding)
        }
        .frame(width: Design.railWidth, height: store.railHeight)
        .background(GlassBackground(opacity: store.railOpacity))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .glassStroke(cornerRadius: 24)
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(dropBox.value ? Design.teal.opacity(0.9) : Color.clear, lineWidth: 2)
        )
        .overlay(alignment: .top) {
            // 悬停应用名称胶囊：栏内浮现、即时显示，绝不改窗口 frame
            if let hovered = store.hoveredApp, !store.railCollapsed {
                Text(store.isSmart(hovered)
                     ? "\(lang.appDisplayName(hovered.name)) · \(lang.t("常用", "Frequent"))"
                     : lang.appDisplayName(hovered.name))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    // 固定尺寸：换名时胶囊不伸缩抖动
                    .frame(width: 92, height: 24)
                    .background(
                        Capsule().fill(Color.black.opacity(0.62))
                            .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 1))
                    )
                    .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
                    .padding(.top, 64)
                    .allowsHitTesting(false)
            }
        }
        // 不对整栏加隐式动画：悬停换名只换胶囊文字，栏体完全静止
        .overlay(alignment: store.side == .right ? .trailing : .leading) {
            // 收起为贴边细条时，露出的边缘上显示一个青色小把手圆点
            if store.railCollapsed {
                Circle()
                    .fill(Design.teal)
                    .frame(width: 5, height: 5)
                    .padding(store.side == .right ? .trailing : .leading, 2.5)
            }
        }
        // 注意：这里绝不能挂整栏 .contextMenu，否则 SwiftUI 会在
        // hosting 层抢走天气区右键（v2.3 实测弹「添加应用」）。
        // 添加应用右键已只挂应用网格区，天气区右键归刷新菜单。
        .onDrop(of: [UTType.fileURL], isTargeted: $dropBox.value) { providers in
            for provider in providers {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    if let data = item as? Data,
                       let url = URL(dataRepresentation: data, relativeTo: nil) {
                        DispatchQueue.main.async { store.add(url: url) }
                    }
                }
            }
            return true
        }
        .onAppear { weather.start() }
    }

}

/// 竖栏根视图：窗口尺寸固定，悬停只做图标缩放，绝不改窗口 frame
struct RailRootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        RailView()
            .frame(width: Design.railWidth, height: store.railHeight)
            .environment(\.colorScheme, .dark)
    }
}

// MARK: - 弹出小面板共用

struct PopoverHeader: View {
    let eyebrow: String
    let eyebrowColor: Color
    let title: String
    @EnvironmentObject var store: Store
    @ObservedObject var lang = L10n.shared

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Eyebrow(text: eyebrow, color: eyebrowColor)
                Text(title)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Spacer()
            Button {
                store.popover = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.white.opacity(0.10)))
            }
            .buttonStyle(PressableButtonStyle())
            .help(lang.t("关闭", "Close"))
        }
    }
}

/// 白色胶囊主按钮（深色玻璃上）
struct PrimaryCapsuleButton: View {
    let title: String
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Capsule().fill(Color.white.opacity(disabled ? 0.30 : 0.95)))
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(disabled)
    }
}

/// 描边胶囊次按钮
struct GhostCapsuleButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
        }
        .buttonStyle(PressableButtonStyle())
    }
}

// MARK: - 呼吸（弹出面板）

/// 呼吸阶段：吸气 / 屏息 / 呼气（文案双语，语言切换即时生效）
enum BreathPhaseKind {
    case inhale, hold, exhale

    var displayName: String {
        switch self {
        case .inhale: return L10n.shared.t("吸气", "Inhale")
        case .hold: return L10n.shared.t("屏息", "Hold")
        case .exhale: return L10n.shared.t("呼气", "Exhale")
        }
    }
}

struct BreathPattern: Identifiable {
    let id: Int
    /// (阶段, 秒数, 圆圈缩放)
    let phases: [(BreathPhaseKind, Double, CGFloat)]

    var name: String {
        switch id {
        case 1: return L10n.shared.t("专注", "Focus")
        case 2: return L10n.shared.t("助眠", "Sleep")
        default: return L10n.shared.t("放松", "Relax")
        }
    }

    var hint: String {
        phases.map {
            L10n.shared.isChinese
                ? "\(Int($0.1)) 秒\($0.0.displayName)"
                : "\(Int($0.1))s \($0.0.displayName.lowercased())"
        }.joined(separator: " · ")
    }

    /// 放松 4-4-6 / 专注 4-4-4-4 / 助眠 4-7-8
    static let all: [BreathPattern] = [
        BreathPattern(id: 0, phases: [(.inhale, 4, 1.18),
                                      (.hold, 4, 1.18),
                                      (.exhale, 6, 0.78)]),
        BreathPattern(id: 1, phases: [(.inhale, 4, 1.18),
                                      (.hold, 4, 1.18),
                                      (.exhale, 4, 0.78),
                                      (.hold, 4, 0.78)]),
        BreathPattern(id: 2, phases: [(.inhale, 4, 1.18),
                                      (.hold, 7, 1.18),
                                      (.exhale, 8, 0.78)]),
    ]
}

/// 呼吸会话模型（单例）：小面板选模式/声音，开始后进入全屏沉浸呼吸。
/// 圆圈缩放由逐帧插值驱动，暂停时真正冻结（动画与倒计时都不走）。
final class BreathingModel: ObservableObject {
    static let shared = BreathingModel()

    @Published var patternIndex = 0 {
        didSet {
            UserDefaults.standard.set(patternIndex, forKey: patternKey)
        }
    }
    @Published var phaseKind: BreathPhaseKind?
    /// 当前阶段剩余秒数（全屏倒计时显示）
    @Published var remainingSeconds = 0
    @Published var scale: CGFloat = 0.78
    @Published var running = false
    @Published var paused = false
    @Published var cycles = 0
    /// 是否处于全屏呼吸（AppDelegate 据此开关全屏面板）
    @Published var isFullscreen = false

    private let patternKey = "deskIsland.breathPattern"
    private var task: Task<Void, Never>?

    private init() {
        let saved = UserDefaults.standard.integer(forKey: patternKey)
        patternIndex = min(max(saved, 0), BreathPattern.all.count - 1)
    }

    var pattern: BreathPattern {
        BreathPattern.all[min(max(patternIndex, 0), BreathPattern.all.count - 1)]
    }

    var phaseText: String { phaseKind?.displayName ?? "" }

    /// 开始全屏呼吸：声音淡入，AppDelegate 收到 isFullscreen 后铺满屏幕
    func startFullscreen() {
        task?.cancel()
        running = true
        paused = false
        cycles = 0
        isFullscreen = true
        BreathAudio.shared.start()
        let pattern = self.pattern
        task = Task { @MainActor in
            while !Task.isCancelled {
                for (kind, seconds, targetScale) in pattern.phases {
                    if Task.isCancelled { return }
                    phaseKind = kind
                    let startScale = scale
                    var elapsed = 0.0
                    remainingSeconds = Int(seconds.rounded())
                    while elapsed < seconds {
                        try? await Task.sleep(nanoseconds: 50_000_000)
                        if Task.isCancelled { return }
                        if paused { continue }
                        elapsed += 0.05
                        let progress = min(1.0, elapsed / seconds)
                        // smoothstep 缓动：吸/呼都柔和起停
                        let eased = progress * progress * (3 - 2 * progress)
                        scale = startScale
                            + (targetScale - startScale) * CGFloat(eased)
                        remainingSeconds = max(1, Int((seconds - elapsed).rounded(.up)))
                    }
                    scale = targetScale
                }
                cycles += 1
            }
        }
    }

    /// 暂停 / 继续：暂停时圆圈与倒计时冻结，声音淡出；继续时声音淡入
    func togglePause() {
        guard running else { return }
        paused.toggle()
        if paused {
            BreathAudio.shared.fadeOutAndStop()
        } else {
            BreathAudio.shared.start()
        }
    }

    /// 结束：退出全屏、声音淡出，回到竖栏（不自动重开小面板）
    func stop() {
        task?.cancel()
        task = nil
        running = false
        paused = false
        isFullscreen = false
        phaseKind = nil
        remainingSeconds = 0
        withAnimation(.easeInOut(duration: 1)) {
            scale = 0.78
        }
        BreathAudio.shared.fadeOutAndStop()
    }
}

// MARK: - 呼吸声音（AVAudioEngine 程序化生成，无外部音频文件）

/// 呼吸伴随声音：关 / 白噪音（粉红噪声）/ 雨声（滤波噪声 + 水滴）/ 轻音乐（和弦垫音 + 慢琶音）
enum BreathSound: String, CaseIterable, Identifiable {
    case off = "关"
    case whiteNoise = "白噪音"
    case rain = "雨声"
    case music = "轻音乐"
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off: return L10n.shared.t("关", "Off")
        case .whiteNoise: return L10n.shared.t("白噪音", "White Noise")
        case .rain: return L10n.shared.t("雨声", "Rain")
        case .music: return L10n.shared.t("轻音乐", "Music")
        }
    }
}

/// 实时合成器：在音频渲染线程逐采样生成，状态只在渲染线程读写
/// （mode / targetGain / rampRate 由主线程写入，均为简单标量）
final class BreathSoundGenerator {
    var mode: BreathSound = .off
    var targetGain: Float = 0
    /// 增益逼近目标的速率（淡入慢、淡出稍快）
    var rampRate: Float = 0.00006
    private var gain: Float = 0
    private let sampleRate: Double = 44100

    // 粉红噪声（Paul Kellet 滤波器组）
    private var pink: [Float] = [0, 0, 0, 0, 0, 0, 0]
    // 雨声
    private var rainLow: Float = 0
    private var rainGain: Float = 0.7
    private var dropletEnv: Float = 0
    private var dropletPhase: Double = 0
    private var dropletFreq: Double = 1400
    // 轻音乐
    private var time: Double = 0
    private var padPhases: [Double] = [0, 0, 0, 0]
    private var arpPhase: Double = 0
    private var arpFreq: Double = 523.25
    private var arpEnv: Float = 0
    private var nextArpTime: Double = 0.5
    private var delayBuffer: [Float] = [Float](repeating: 0, count: 19845) // 约 0.45 秒
    private var delayIndex = 0

    private func white() -> Float { Float.random(in: -1...1) }

    private func pinkNoise() -> Float {
        let w = white()
        pink[0] = 0.99886 * pink[0] + w * 0.0555179
        pink[1] = 0.99332 * pink[1] + w * 0.0750759
        pink[2] = 0.96900 * pink[2] + w * 0.1538520
        pink[3] = 0.86650 * pink[3] + w * 0.3104856
        pink[4] = 0.55000 * pink[4] + w * 0.5329522
        pink[5] = -0.7616 * pink[5] - w * 0.0168980
        let out = pink[0] + pink[1] + pink[2] + pink[3] + pink[4] + pink[5]
            + pink[6] + w * 0.5362
        pink[6] = w * 0.115926
        return out * 0.11
    }

    private func rainSample() -> Float {
        // 低通噪声作雨幕底噪，幅度缓慢起伏
        rainLow += 0.06 * (white() - rainLow)
        rainGain += (Float.random(in: 0.55...0.95) - rainGain) * 0.00003
        var sample = (rainLow * 1.6 + pinkNoise() * 0.35) * rainGain
        // 随机细密水滴：短促下滑正弦
        if dropletEnv < 0.001, Float.random(in: 0...1) < 0.00045 {
            dropletEnv = Float.random(in: 0.05...0.13)
            dropletFreq = Double.random(in: 900...2600)
            dropletPhase = 0
        }
        if dropletEnv >= 0.001 {
            dropletPhase += 2 * Double.pi * dropletFreq / sampleRate
            sample += Float(sin(dropletPhase)) * dropletEnv
            dropletFreq *= 0.9996
            dropletEnv *= 0.9993
        }
        return sample
    }

    private func musicSample() -> Float {
        time += 1 / sampleRate
        // 和弦进行 Cmaj7 - Am7 - Fmaj7 - G，每 9 秒换一个，2.5 秒交叉淡化
        let roots: [Double] = [130.81, 110.0, 87.31, 98.0]
        let intervals: [[Double]] = [[0, 4, 7, 11], [0, 3, 7, 10],
                                     [0, 4, 7, 11], [0, 4, 7, 11]]
        let chordLength = 9.0
        let chordIndex = Int(time / chordLength) % roots.count
        let chordTime = time.truncatingRemainder(dividingBy: chordLength)
        let fade = min(1.0, chordTime / 2.5)
        var pad: Double = 0
        for voice in 0..<4 {
            let current = roots[chordIndex]
                * pow(2.0, intervals[chordIndex][voice] / 12.0) * 2
            let previousIndex = (chordIndex + roots.count - 1) % roots.count
            let previous = roots[previousIndex]
                * pow(2.0, intervals[previousIndex][voice] / 12.0) * 2
            let freq = previous + (current - previous) * fade
            padPhases[voice] += 2 * Double.pi * freq / sampleRate
            let tremolo = 0.75 + 0.25 * sin(2 * Double.pi * 0.07 * time
                                            + Double(voice) * 1.7)
            pad += sin(padPhases[voice]) * tremolo
        }
        pad *= 0.055
        // 五声音阶慢琶音
        if time >= nextArpTime {
            let scale: [Double] = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5]
            arpFreq = scale.randomElement() ?? 523.25
            arpEnv = 0.16
            arpPhase = 0
            nextArpTime = time + Double.random(in: 1.6...2.6)
        }
        arpPhase += 2 * Double.pi * arpFreq / sampleRate
        let arp = (sin(arpPhase) + 0.3 * sin(2 * arpPhase)) * Double(arpEnv)
        arpEnv *= 0.99997
        // 简单反馈延迟，营造混响感
        let dry = Float(pad + arp)
        let delayed = delayBuffer[delayIndex]
        delayBuffer[delayIndex] = dry + delayed * 0.34
        delayIndex = (delayIndex + 1) % delayBuffer.count
        return dry + delayed * 0.45
    }

    /// 生成一帧单声道采样（双声道共用，听感居中柔和）
    func render(frameCount: Int) -> [Float] {
        var samples = [Float](repeating: 0, count: frameCount)
        for index in 0..<frameCount {
            gain += (targetGain - gain) * rampRate
            if abs(targetGain - gain) < 0.0001 { gain = targetGain }
            let raw: Float
            switch mode {
            case .off: raw = 0
            case .whiteNoise: raw = pinkNoise() * 0.9
            case .rain: raw = rainSample() * 0.8
            case .music: raw = musicSample()
            }
            samples[index] = raw * gain
        }
        return samples
    }
}

/// 呼吸声音引擎管理：选择与音量持久化，开始淡入、停止淡出
final class BreathAudio: ObservableObject {
    static let shared = BreathAudio()

    @Published var selection: BreathSound = .whiteNoise {
        didSet {
            UserDefaults.standard.set(selection.rawValue, forKey: selectionKey)
            generator.mode = selection
            if isPlaying {
                if selection == .off || BreathingModel.shared.paused {
                    fadeOutAndStop()
                } else {
                    applyGain(fadeIn: false)
                }
            }
        }
    }
    /// 音量 0...1（实际输出再乘克制系数，避免吵）
    @Published var volume: Double = 0.5 {
        didSet {
            UserDefaults.standard.set(volume, forKey: volumeKey)
            if isPlaying && !BreathingModel.shared.paused { applyGain(fadeIn: false) }
        }
    }

    private let selectionKey = "deskIsland.breathSound"
    private let volumeKey = "deskIsland.breathVolume"
    private let generator = BreathSoundGenerator()
    private var engine: AVAudioEngine?
    private var sourceNode: AVAudioSourceNode?
    private var isPlaying = false
    private var stopWorkItem: DispatchWorkItem?

    private init() {
        if let raw = UserDefaults.standard.string(forKey: selectionKey),
           let saved = BreathSound(rawValue: raw) {
            selection = saved
        }
        if UserDefaults.standard.object(forKey: volumeKey) != nil {
            volume = UserDefaults.standard.double(forKey: volumeKey)
        }
        generator.mode = selection
    }

    private func applyGain(fadeIn: Bool) {
        generator.rampRate = fadeIn ? 0.00006 : 0.0002
        generator.targetGain = Float(volume) * 0.55
    }

    func start() {
        guard selection != .off else { return }
        stopWorkItem?.cancel()
        stopWorkItem = nil
        generator.mode = selection
        if isPlaying {
            applyGain(fadeIn: true)
            return
        }
        let engine = AVAudioEngine()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100,
                                         channels: 2) else { return }
        let generator = self.generator
        let source = AVAudioSourceNode { _, _, frameCount, audioBufferList in
            let samples = generator.render(frameCount: Int(frameCount))
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            for buffer in buffers {
                guard let data = buffer.mData else { continue }
                let pointer = data.assumingMemoryBound(to: Float.self)
                for index in 0..<Int(frameCount) {
                    pointer[index] = samples[index]
                }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            return
        }
        self.engine = engine
        self.sourceNode = source
        isPlaying = true
        applyGain(fadeIn: true)
    }

    func fadeOutAndStop() {
        guard isPlaying else { return }
        generator.rampRate = 0.00008
        generator.targetGain = 0
        stopWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.engine?.stop()
            if let source = self.sourceNode { self.engine?.detach(source) }
            self.engine = nil
            self.sourceNode = nil
            self.isPlaying = false
        }
        stopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }
}

struct BreathingView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var model = BreathingModel.shared
    @ObservedObject var audio = BreathAudio.shared
    @ObservedObject var lang = L10n.shared

    private var patterns: [BreathPattern] { BreathPattern.all }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PopoverHeader(eyebrow: lang.t("呼吸", "BREATHE"), eyebrowColor: Design.teal,
                          title: lang.t("慢下来", "Slow Down"))

            Spacer(minLength: 0)

            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 0.78, green: 0.94, blue: 0.91),
                                                  Color(red: 0.42, green: 0.80, blue: 0.73),
                                                  Design.teal],
                                         center: UnitPoint(x: 0.35, y: 0.3),
                                         startRadius: 8, endRadius: 80))
                    .frame(width: 116, height: 116)
                    .shadow(color: Design.teal.opacity(0.40), radius: 24, y: 10)
                    .scaleEffect(model.scale)
                Text(model.phaseText.isEmpty ? lang.t("准备", "Ready") : model.phaseText)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 156)

            HStack(spacing: 26) {
                ForEach(Array(patterns.enumerated()), id: \.offset) { index, pattern in
                    Button {
                        model.patternIndex = index
                    } label: {
                        VStack(spacing: 5) {
                            Text(pattern.name)
                                .font(.system(size: 14,
                                              weight: model.patternIndex == index ? .semibold : .regular))
                                .foregroundStyle(model.patternIndex == index ? .white : .secondary)
                            Circle()
                                .fill(model.patternIndex == index ? Design.teal : Color.clear)
                                .frame(width: 5, height: 5)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity)

            Text(patterns[model.patternIndex].hint
                 + lang.t(" · 全屏呼吸", " · Full Screen"))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)

            // 伴随声音：关 / 白噪音 / 雨声 / 轻音乐 + 音量
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.wave.2")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    ForEach(BreathSound.allCases) { sound in
                        Button {
                            audio.selection = sound
                        } label: {
                            Text(sound.displayName)
                                .font(.system(size: 12.5,
                                              weight: audio.selection == sound ? .semibold : .regular))
                                .foregroundStyle(audio.selection == sound ? .black : .white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule().fill(audio.selection == sound
                                                   ? Color.white.opacity(0.95)
                                                   : Color.white.opacity(0.10))
                                )
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
                if audio.selection != .off {
                    HStack(spacing: 10) {
                        Image(systemName: "speaker")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Slider(value: Binding(
                            get: { audio.volume },
                            set: { audio.volume = $0 }
                        ), in: 0...1)
                        .tint(Design.teal)
                        Image(systemName: "speaker.wave.3")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 6)
                }
            }
            .padding(.bottom, 16)

            PrimaryCapsuleButton(title: lang.t("开始呼吸", "Start Breathing")) {
                // 关闭小面板，进入全屏沉浸呼吸
                model.startFullscreen()
                store.popover = nil
            }

            if model.cycles > 0 {
                Text(lang.t("已完成 \(model.cycles) 轮", "\(model.cycles) cycles done"))
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
            }

            Spacer(minLength: 0)
        }
        .padding(20)
    }
}


// MARK: - 全屏呼吸（沉浸式，覆盖菜单栏与程序坞）

/// 全屏呼吸：背景复用专注全屏主题渐变（极光/晨雾/暮色/墨夜，跟随设置），
/// 中央大呼吸圆 + 多层光晕圆环与节奏同步，底部暂停/声音/音量/结束，Esc 退出。
struct BreathingFullscreenView: View {
    @ObservedObject var model = BreathingModel.shared
    @ObservedObject var audio = BreathAudio.shared
    @ObservedObject var focus = FocusModel.shared
    @ObservedObject var lang = L10n.shared

    var body: some View {
        let theme = focus.fullscreenTheme
        let foreground = theme.isLight ? Color.black.opacity(0.85) : Color.white
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: theme.gradientColors,
                               startPoint: .topLeading,
                               endPoint: .bottomTrailing)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    // 顶部：模式名 + 已完成轮数
                    VStack(spacing: 6) {
                        Text(lang.t("\(model.pattern.name)呼吸",
                                    "\(model.pattern.name) Breathing"))
                            .font(.system(size: 15, weight: .medium))
                            .tracking(3)
                            .foregroundStyle(foreground.opacity(0.75))
                        if model.cycles > 0 {
                            Text(lang.t("已完成 \(model.cycles) 轮",
                                        "\(model.cycles) cycles done"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(foreground.opacity(0.50))
                        }
                    }
                    .padding(.top, 44)

                    Spacer(minLength: 0)

                    breathingCircle(diameter: min(geo.size.width, geo.size.height) * 0.36,
                                    foreground: foreground)

                    Text(model.paused
                         ? lang.t("已暂停", "Paused")
                         : lang.t("跟着圆圈的节奏，慢慢来",
                                  "Follow the circle, nice and slow"))
                        .font(.system(size: 15))
                        .foregroundStyle(foreground.opacity(0.65))
                        .padding(.top, 36)

                    Spacer(minLength: 0)

                    controls(foreground: foreground, isLight: theme.isLight)

                    Text(lang.t("按 Esc 结束", "Press Esc to end"))
                        .font(.system(size: 12))
                        .foregroundStyle(foreground.opacity(0.45))
                        .padding(.top, 14)
                        .padding(.bottom, 36)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onExitCommand { model.stop() }
    }

    /// 中央大呼吸圆：多层光晕圆环 + 渐变圆，缩放与吸/屏/呼节奏同步
    private func breathingCircle(diameter: CGFloat, foreground: Color) -> some View {
        ZStack {
            ForEach(0..<3, id: \.self) { ring in
                Circle()
                    .stroke(foreground.opacity(0.20 - Double(ring) * 0.06),
                            lineWidth: 1.5)
                    .frame(width: diameter * (1.22 + CGFloat(ring) * 0.24),
                           height: diameter * (1.22 + CGFloat(ring) * 0.24))
                    .scaleEffect(model.scale)
            }
            Circle()
                .fill(RadialGradient(colors: [Color(red: 0.85, green: 0.97, blue: 0.94),
                                              Color(red: 0.45, green: 0.83, blue: 0.75),
                                              Design.teal],
                                     center: UnitPoint(x: 0.35, y: 0.30),
                                     startRadius: diameter * 0.06,
                                     endRadius: diameter * 0.55))
                .frame(width: diameter, height: diameter)
                .shadow(color: Design.teal.opacity(0.55),
                        radius: diameter * 0.16, y: diameter * 0.05)
                .scaleEffect(model.scale)
            VStack(spacing: 8) {
                Text(model.phaseText.isEmpty
                     ? lang.t("准备", "Ready") : model.phaseText)
                    .font(.system(size: 36, weight: .medium))
                    .foregroundStyle(.white)
                if model.remainingSeconds > 0 {
                    Text("\(model.remainingSeconds)")
                        .font(.system(size: 22, weight: .light))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .frame(width: diameter * 1.62, height: diameter * 1.62)
    }

    /// 底部控制胶囊：暂停/继续 · 声音切换 · 音量 · 结束
    private func controls(foreground: Color, isLight: Bool) -> some View {
        HStack(spacing: 14) {
            Button {
                model.togglePause()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: model.paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text(model.paused ? lang.t("继续", "Resume")
                                      : lang.t("暂停", "Pause"))
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(foreground)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Capsule().fill(foreground.opacity(0.14)))
            }
            .buttonStyle(PressableButtonStyle())

            Divider()
                .frame(height: 22)
                .overlay(foreground.opacity(0.25))

            HStack(spacing: 6) {
                ForEach(BreathSound.allCases) { sound in
                    Button {
                        audio.selection = sound
                        if !model.paused && sound != .off { audio.start() }
                    } label: {
                        Text(sound.displayName)
                            .font(.system(size: 12.5,
                                          weight: audio.selection == sound
                                              ? .semibold : .regular))
                            .foregroundStyle(audio.selection == sound
                                             ? (isLight ? Color.white : Color.black)
                                             : foreground)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(audio.selection == sound
                                               ? foreground.opacity(0.95)
                                               : foreground.opacity(0.10))
                            )
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }

            if audio.selection != .off {
                HStack(spacing: 8) {
                    Image(systemName: "speaker")
                        .font(.system(size: 11))
                        .foregroundStyle(foreground.opacity(0.7))
                    Slider(value: Binding(
                        get: { audio.volume },
                        set: { audio.volume = $0 }
                    ), in: 0...1)
                    .frame(width: 96)
                    .tint(Design.teal)
                    Image(systemName: "speaker.wave.3")
                        .font(.system(size: 11))
                        .foregroundStyle(foreground.opacity(0.7))
                }
            }

            Divider()
                .frame(height: 22)
                .overlay(foreground.opacity(0.25))

            Button {
                model.stop()
            } label: {
                Text(lang.t("结束", "End"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isLight ? Color.white : Color.black)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(foreground.opacity(0.95)))
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(
            Capsule().fill((isLight ? Color.white : Color.black).opacity(0.28))
        )
        .overlay(
            Capsule().stroke(foreground.opacity(0.18), lineWidth: 1)
        )
    }
}

// MARK: - 播客（弹出面板 + 声波条）

struct WaveformView: View {
    let playing: Bool
    @StateObject private var phaseBox = BoolState()

    var body: some View {
        HStack(alignment: .center, spacing: 2.5) {
            ForEach(0..<22, id: \.self) { index in
                Capsule()
                    .fill(Color.white.opacity(0.45))
                    .frame(width: 3, height: barHeight(index))
                    .scaleEffect(y: playing && phaseBox.value ? 0.45 : 1.0, anchor: .center)
                    .animation(
                        playing
                            ? .easeInOut(duration: 0.55)
                                .repeatForever(autoreverses: true)
                                .delay(Double(index) * 0.07)
                            : .easeOut(duration: 0.3),
                        value: phaseBox.value
                    )
            }
        }
        .frame(height: 22)
        .onChange(of: playing) { isPlaying in
            phaseBox.value = isPlaying
        }
    }

    private func barHeight(_ index: Int) -> CGFloat {
        5 + CGFloat(abs(sin(Double(index) * 1.35))) * 15
    }
}

struct PodcastPopoverView: View {
    @ObservedObject var podcasts = PodcastStore.shared
    @ObservedObject var lang = L10n.shared
    @StateObject private var playingBox = BoolState()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PopoverHeader(eyebrow: lang.t("播客", "PODCASTS"), eyebrowColor: Design.rose,
                          title: lang.t("热门播客", "Top Podcasts"))

            Hairline().padding(.vertical, 16)

            HStack(spacing: 14) {
                artwork
                VStack(alignment: .leading, spacing: 4) {
                    Text(podcasts.current?.title ?? lang.t("正在加载热门播客…", "Loading top podcasts…"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                    Text(podcasts.current?.artist ?? "")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }

            WaveformView(playing: playingBox.value)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Button {
                    playingBox.value.toggle()
                    // 实际播放在播客 App 中进行，声波律动只是视觉反馈
                    podcasts.openCurrent()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: playingBox.value ? "pause.fill" : "play.fill")
                            .font(.system(size: 13, weight: .semibold))
                        Text(playingBox.value ? lang.t("已打开播客", "Opened in Podcasts")
                                              : lang.t("播放", "Play"))
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundStyle(Color.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.white.opacity(0.95)))
                }
                .buttonStyle(PressableButtonStyle())

                Button {
                    playingBox.value = false
                    podcasts.next()
                } label: {
                    Text(lang.t("换一档", "Next"))
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
                }
                .buttonStyle(PressableButtonStyle())
                .help(lang.t("下一档热门播客", "Next top podcast"))
            }
        }
        .padding(20)
        .onAppear { podcasts.start() }
    }

    @ViewBuilder
    private var artwork: some View {
        if let url = podcasts.current?.imageURL {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    artworkPlaceholder
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.30), radius: 10, y: 5)
        } else {
            artworkPlaceholder
        }
    }

    private var artworkPlaceholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.94, green: 0.64, blue: 0.37),
                                              Design.rose],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "mic.fill")
                .font(.system(size: 26))
                .foregroundStyle(.white)
        }
        .frame(width: 72, height: 72)
        .shadow(color: Design.rose.opacity(0.35), radius: 10, y: 5)
    }
}

/// 弹出小面板根视图：320×420 深色玻璃
struct PopoverRootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack {
            GlassBackground()
            switch store.popover {
            case .breathing:
                BreathingView()
            case .podcast:
                PodcastPopoverView()
            case nil:
                Color.clear
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .glassStroke(cornerRadius: 24)
        .frame(width: Design.popoverSize.width, height: Design.popoverSize.height)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - 顶部专注条（移植「呼吸」：白色半透明大圆角细长条，贴在桌面层）

/// 浅色毛玻璃（顶栏/设置用，与竖栏的深色玻璃区分）
struct LightBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .aqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        // 固定 active：窗口激活状态变化时玻璃材质不闪
        if nsView.state != .active { nsView.state = .active }
    }
}

/// 表盘式圆形时长按钮：圆周刻度线 + 大数字 + 小字「分钟」
struct DialButton: View {
    @ObservedObject var lang = L10n.shared
    let minutes: Int
    let selected: Bool
    let scale: CGFloat
    let action: () -> Void

    @StateObject private var hover = BoolState()

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(selected ? Color.black.opacity(0.88) : Color.white)
                    .overlay(
                        Circle().stroke(Color.black.opacity(selected ? 0.88 : 0.14),
                                        lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
                // 钟表表盘刻度
                ForEach(0..<12, id: \.self) { index in
                    Rectangle()
                        .fill((selected ? Color.white : Color.black)
                            .opacity(index % 3 == 0 ? 0.55 : 0.25))
                        .frame(width: 1.2 * scale,
                               height: (index % 3 == 0 ? 5 : 3) * scale)
                        .offset(y: -22 * scale)
                        .rotationEffect(.degrees(Double(index) * 30))
                }
                VStack(spacing: 0) {
                    Text("\(minutes)")
                        .font(.system(size: 16 * scale, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(selected ? .white : Color.black.opacity(0.85))
                    Text(lang.t("分钟", "min"))
                        .font(.system(size: 8 * scale))
                        .foregroundStyle(selected
                                         ? Color.white.opacity(0.75)
                                         : Color.black.opacity(0.45))
                }
            }
            .frame(width: 54 * scale, height: 54 * scale)
            .scaleEffect(hover.value ? 1.06 : 1.0)
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovering in hover.set(hovering) }
        .animation(.easeOut(duration: 0.15), value: hover.value)
        .help(lang.t("专注 \(minutes) 分钟", "Focus for \(minutes) min"))
    }
}

/// 顶栏右侧小圆形图标按钮（月亮/设置/减号）
struct TopBarIconButton: View {
    let symbol: String
    let helpText: String
    let scale: CGFloat
    let action: () -> Void

    @StateObject private var hover = BoolState()

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15 * scale, weight: .medium))
                .foregroundStyle(Color.black.opacity(0.72))
                .frame(width: 38 * scale, height: 38 * scale)
                .background(
                    Circle().fill(Color.black.opacity(hover.value ? 0.08 : 0.04))
                )
                .overlay(Circle().stroke(Color.black.opacity(0.10), lineWidth: 1))
                .scaleEffect(hover.value ? 1.06 : 1.0)
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovering in hover.set(hovering) }
        .animation(.easeOut(duration: 0.15), value: hover.value)
        .help(helpText)
    }
}

/// 运行态「完成」：极简小圆描边 + 细对勾，悬停变绿填充白勾
struct CompleteCircleButton: View {
    @ObservedObject var lang = L10n.shared
    let scale: CGFloat
    let action: () -> Void

    @StateObject private var hover = BoolState()

    var body: some View {
        Button(action: action) {
            Image(systemName: "checkmark")
                .font(.system(size: 11 * scale, weight: .semibold))
                .foregroundStyle(hover.value ? Color.white : Color.black.opacity(0.55))
                .frame(width: 32 * scale, height: 32 * scale)
                .background(
                    Circle().fill(hover.value
                                  ? Color(red: 0.16, green: 0.68, blue: 0.32)
                                  : Color.clear)
                )
                .overlay(
                    Circle().stroke(hover.value
                                    ? Color(red: 0.16, green: 0.68, blue: 0.32)
                                    : Color.black.opacity(0.22),
                                    lineWidth: 1)
                )
                .scaleEffect(hover.value ? 1.06 : 1.0)
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovering in hover.set(hovering) }
        .animation(.easeOut(duration: 0.15), value: hover.value)
        .help(lang.t("完成", "Done"))
    }
}

/// 运行态「取消」：极简小圆描边 + 细叉，悬停变红填充白叉（不计数）
struct CancelCircleButton: View {
    @ObservedObject var lang = L10n.shared
    let scale: CGFloat
    let action: () -> Void

    @StateObject private var hover = BoolState()

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 10 * scale, weight: .semibold))
                .foregroundStyle(hover.value ? Color.white : Color.black.opacity(0.55))
                .frame(width: 32 * scale, height: 32 * scale)
                .background(
                    Circle().fill(hover.value
                                  ? Color(red: 0.85, green: 0.26, blue: 0.24)
                                  : Color.clear)
                )
                .overlay(
                    Circle().stroke(hover.value
                                    ? Color(red: 0.85, green: 0.26, blue: 0.24)
                                    : Color.black.opacity(0.22),
                                    lineWidth: 1)
                )
                .scaleEffect(hover.value ? 1.06 : 1.0)
                .contentShape(Circle())
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovering in hover.set(hovering) }
        .animation(.easeOut(duration: 0.15), value: hover.value)
        .help(lang.t("取消", "Cancel"))
    }
}

struct FocusTopBarView: View {
    @ObservedObject var focus = FocusModel.shared
    @ObservedObject var lang = L10n.shared

    private var s: CGFloat { CGFloat(focus.scale) }

    var body: some View {
        HStack(alignment: .center, spacing: 14 * s) {
            // 左端圆形徽章：今日完成数
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.65))
                    .overlay(Circle().stroke(Color.black.opacity(0.16), lineWidth: 1))
                Text("\(focus.completedCount)")
                    .font(.system(size: 19 * s, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.black.opacity(0.80))
            }
            .frame(width: 52 * s, height: 52 * s)
            .help(lang.t("今天已完成 \(focus.completedCount) 件",
                         "\(focus.completedCount) done today"))

            topBarDivider

            // 中部：输入态大字输入框 / 运行态任务名（弹性填满）+ 倒计时按钮组靠右。
            // 运行态不再显示表盘/自定义/月亮，避免挤压倒计时换行、右侧留白。
            if focus.isRunning {
                runningCenter
            } else {
                inputCenter
            }

            if !focus.isRunning {
            // 表盘时长：30、15、5、10、60、90
            HStack(spacing: 8 * s) {
                ForEach([30, 15, 5, 10, 60, 90], id: \.self) { minutes in
                    DialButton(minutes: minutes,
                               selected: focus.selectedMinutes == minutes
                                   && focus.mode == .focus,
                               scale: s) {
                        focus.start(minutes: minutes)
                    }
                }
            }

            // 绿色小圆点 + 自定义时长
            HStack(spacing: 5 * s) {
                Button {
                    focus.startCustom()
                } label: {
                    HStack(spacing: 6 * s) {
                        Circle()
                            .fill(Color(red: 0.20, green: 0.78, blue: 0.35))
                            .frame(width: 9 * s, height: 9 * s)
                        Text(lang.t("\(focus.customMinutes) 分钟", "\(focus.customMinutes) min"))
                            .font(.system(size: 13.5 * s, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(Color.black.opacity(0.80))
                    }
                    .padding(.horizontal, 10 * s)
                    .frame(height: 38 * s)
                    .background(Capsule().fill(Color.black.opacity(0.04)))
                    .overlay(Capsule().stroke(Color.black.opacity(0.10), lineWidth: 1))
                }
                .buttonStyle(PressableButtonStyle())
                .help(lang.t("自定义时长 \(focus.customMinutes) 分钟，点击开始",
                                 "Custom \(focus.customMinutes) min — click to start"))

                VStack(spacing: 2) {
                    Button {
                        focus.adjustCustom(by: 1)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 9 * s, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(0.55))
                            .frame(width: 18 * s, height: 16 * s)
                    }
                    .buttonStyle(PressableButtonStyle())
                    .help(lang.t("自定义时长 +1 分钟", "Custom duration +1 min"))
                    Button {
                        focus.adjustCustom(by: -1)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9 * s, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(0.55))
                            .frame(width: 18 * s, height: 16 * s)
                    }
                    .buttonStyle(PressableButtonStyle())
                    .help(lang.t("自定义时长 -1 分钟", "Custom duration −1 min"))
                }
            }

            topBarDivider

            // 预设菜单：多项预设事项一键开始（设置里增删改）
            Menu {
                if focus.presets.isEmpty {
                    Text(lang.t("暂无预设，在设置里添加",
                                "No presets yet — add some in Settings"))
                }
                ForEach(focus.presets) { preset in
                    Button {
                        focus.startPreset(preset)
                    } label: {
                        Text("\(focus.presetDisplayName(preset)) · "
                             + lang.t("\(preset.minutes) 分钟",
                                      "\(preset.minutes) min"))
                    }
                }
            } label: {
                Image(systemName: "list.bullet")
                    .font(.system(size: 15 * s, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.72))
                    .frame(width: 38 * s, height: 38 * s)
                    .background(Circle().fill(Color.black.opacity(0.04)))
                    .overlay(Circle().stroke(Color.black.opacity(0.10),
                                             lineWidth: 1))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(lang.t("专注预设，一键开始", "Focus presets — one click to start"))

            // 月亮 = 小憩 15 分钟；齿轮 = 设置；减号 = 收进菜单栏
            TopBarIconButton(symbol: "moon",
                             helpText: lang.t("小憩 15 分钟", "Nap 15 min"), scale: s) {
                focus.startNap()
            }
            } // 空闲态专属控件结束（表盘/自定义/预设/月亮）

            TopBarIconButton(symbol: "gearshape",
                             helpText: lang.t("设置", "Settings"), scale: s) {
                if !focus.settingsVisible {
                    CountdownModel.shared.syncDraft()
                }
                focus.settingsVisible.toggle()
            }
            TopBarIconButton(symbol: "minus",
                             helpText: lang.t("收进菜单栏", "Collapse to menu bar"), scale: s) {
                focus.collapseBar()
            }

            // 最右拖动把手（竖排小圆点）
            VStack(spacing: 4 * s) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 4 * s) {
                        Circle().fill(Color.black.opacity(0.28))
                            .frame(width: 3.5 * s, height: 3.5 * s)
                        Circle().fill(Color.black.opacity(0.28))
                            .frame(width: 3.5 * s, height: 3.5 * s)
                    }
                }
            }
            .help(lang.t("拖动移动顶栏", "Drag to move"))
        }
        .padding(.horizontal, 22 * s)
        .frame(height: 84 * s)
        .background(
            ZStack {
                LightBlur()
                Color.white.opacity(focus.opacity)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24 * s, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24 * s, style: .continuous)
                .stroke(Color.black.opacity(0.07), lineWidth: 1)
        )
        .environment(\.colorScheme, .light)
    }

    /// 分组发丝线：时长组与工具组之间，垂直居中
    private var topBarDivider: some View {
        Rectangle()
            .fill(Color.black.opacity(0.10))
            .frame(width: 1, height: 38 * s)
    }

    /// 输入态：大字输入框 + 提示文案
    private var inputCenter: some View {
        VStack(alignment: .leading, spacing: 4 * s) {
            TextField(
                "",
                text: $focus.taskText,
                prompt: Text(lang.t("今天最要紧的一件事是…",
                                        "What's the most important thing today?…"))
                    .font(.system(size: 26 * s, weight: .regular))
                    .foregroundColor(Color.black.opacity(0.32))
            )
            .textFieldStyle(.plain)
            .font(.system(size: 26 * s, weight: .medium))
            .foregroundStyle(Color.black.opacity(0.88))
            .onSubmit { focus.startFocus() }
            Text(lang.t("回车确认 · 专注条贴在桌面层，不挡其他窗口",
                            "Press Return · the bar sits on the desktop, behind other windows"))
                .font(.system(size: 11 * s))
                .foregroundStyle(Color.black.opacity(0.40))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(minWidth: 200 * s, maxWidth: .infinity, alignment: .leading)
        .frame(height: 56 * s)
        .layoutPriority(1)
    }

    /// 运行态：任务名弹性填满左侧，倒计时固定宽 + 暂停/取消/完成靠右成组，
    /// 不挤压换行、右侧不留大片空白（表盘等空闲控件运行态不显示）
    private var runningCenter: some View {
        HStack(spacing: 14 * s) {
            VStack(alignment: .leading, spacing: 4 * s) {
                Text(focus.displayTitle)
                    .font(.system(size: 26 * s, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(focus.restRemainingSeconds > 0
                     ? lang.t("休息中 · 还剩 \(focus.restRemainingText)",
                              "Resting · \(focus.restRemainingText) left")
                     : (focus.isPaused
                        ? lang.t("\(focus.mode.label) · 已暂停",
                                 "\(focus.mode.label) · Paused")
                        : focus.mode.label))
                    .font(.system(size: 11 * s))
                    .foregroundStyle(Color.black.opacity(0.45))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 56 * s)
            .layoutPriority(1)

            // 倒计时：等宽数字 + 固定宽度 + 单行不压缩，29:15 永不换行
            Text(focus.remainingText)
                .font(.system(size: 36 * s, weight: .light))
                .monospacedDigit()
                .foregroundStyle(Color.black.opacity(0.85))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: 128 * s, alignment: .trailing)
                .layoutPriority(2)

            HStack(spacing: 9 * s) {
                Button {
                    focus.togglePause()
                } label: {
                    Image(systemName: focus.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 10 * s, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.60))
                        .frame(width: 32 * s, height: 32 * s)
                        .background(Circle().fill(Color.black.opacity(0.04)))
                        .overlay(Circle().stroke(Color.black.opacity(0.14),
                                                 lineWidth: 1))
                        .contentShape(Circle())
                }
                .buttonStyle(PressableButtonStyle())
                .help(focus.isPaused ? lang.t("继续", "Resume")
                                     : lang.t("暂停", "Pause"))

                CancelCircleButton(scale: s) {
                    focus.stop()
                }

                CompleteCircleButton(scale: s) {
                    focus.complete()
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 设置面板（分类菜单式：640×540，左侧两大组分类 + 右侧单页内容，左上角红色关闭钮）

struct SettingsStepperRow: View {
    let title: String
    let note: String
    let valueText: String
    let onMinus: () -> Void
    let onPlus: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.85))
                Text(note)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.black.opacity(0.45))
            }
            Spacer()
            HStack(spacing: 10) {
                stepperButton(symbol: "minus", action: onMinus)
                Text(valueText)
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.black.opacity(0.85))
                    .frame(minWidth: 44)
                stepperButton(symbol: "plus", action: onPlus)
            }
        }
        .padding(.vertical, 10)
    }

    private func stepperButton(symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.70))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.black.opacity(0.05)))
                .overlay(Circle().stroke(Color.black.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(PressableButtonStyle())
    }
}

struct SettingsSliderRow: View {
    let title: String
    let note: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.black.opacity(0.85))
                    Text(note)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.black.opacity(0.45))
                }
                Spacer()
                Text(valueText)
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.black.opacity(0.85))
            }
            Slider(value: $value, in: range)
                .tint(Color(red: 0.16, green: 0.68, blue: 0.32))
        }
        .padding(.vertical, 10)
    }
}

struct SettingsToggleRow: View {
    let title: String
    let note: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.85))
                Text(note)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.black.opacity(0.45))
            }
            Spacer()
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color(red: 0.16, green: 0.68, blue: 0.32))
        }
        .padding(.vertical, 10)
    }
}


/// 设置分类（macOS 系统设置风格左侧菜单），记忆上次打开的分类
enum SettingsCategory: String, CaseIterable {
    case overview, presets, health, appearance, railAppearance, countdown
    /// 左侧分类栏分组：「专注面板」组与「侧边面板」组
    static let focusGroup: [SettingsCategory] =
        [.overview, .presets, .health, .appearance]
    static let railGroup: [SettingsCategory] = [.railAppearance, .countdown]
    var symbol: String {
        switch self {
        case .overview: return "chart.bar"
        case .presets: return "list.bullet"
        case .health: return "heart"
        case .appearance: return "paintbrush"
        case .railAppearance: return "sidebar.right"
        case .countdown: return "calendar"
        }
    }
    func title(_ lang: L10n) -> String {
        switch self {
        case .overview: return lang.t("概览", "Overview")
        case .presets: return lang.t("专注预设", "Focus Presets")
        case .health: return lang.t("健康提醒", "Health Reminders")
        case .appearance: return lang.t("外观与提醒", "Appearance & Alerts")
        case .railAppearance: return lang.t("侧边外观", "Rail Appearance")
        case .countdown: return lang.t("倒计时", "Countdown")
        }
    }
}

final class SettingsNavModel: ObservableObject {
    static let shared = SettingsNavModel()
    @Published var category: SettingsCategory {
        didSet {
            UserDefaults.standard.set(category.rawValue,
                                      forKey: "deskIsland.settingsCategory")
        }
    }
    private init() {
        let raw = UserDefaults.standard.string(forKey: "deskIsland.settingsCategory")
        category = SettingsCategory(rawValue: raw ?? "") ?? .overview
    }
}

struct FocusSettingsView: View {
    @ObservedObject var focus = FocusModel.shared
    @ObservedObject var health = HealthReminderModel.shared
    @ObservedObject var countdown = CountdownModel.shared
    @ObservedObject var store = Store.shared
    @ObservedObject var lang = L10n.shared

    @ObservedObject var nav = SettingsNavModel.shared
    /// 左上角红色关闭钮悬停状态（hover 显示 ×，macOS 红绿灯式）
    @StateObject private var closeHover = BoolState()
    /// 开机自启开关状态（与 SMAppService 实际状态同步，复用菜单栏同一实现）
    @StateObject private var loginState = BoolState()

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // 左侧分类菜单（系统设置风格）：左上角红色关闭钮（红绿灯式），
            // 下方分「专注面板」「侧边面板」两大组
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    closeButton
                    Spacer()
                }
                .padding(.horizontal, 6)
                .padding(.top, 2)
                Text(lang.t("设置", "Settings"))
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.88))
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
                categoryGroupHeader(lang.t("专注面板", "Focus Panel"))
                ForEach(SettingsCategory.focusGroup, id: \.self) { cat in
                    categoryButton(cat)
                }
                categoryGroupHeader(lang.t("侧边面板", "Side Rail"))
                    .padding(.top, 12)
                ForEach(SettingsCategory.railGroup, id: \.self) { cat in
                    categoryButton(cat)
                }
                Spacer()
            }
            .padding(14)
            .frame(width: 176)
            .frame(maxHeight: .infinity)
            .background(Color.black.opacity(0.035))

            Divider()

            // 右侧内容：一次只显示一个分类（页面叠放切换）
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(nav.category.title(lang))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.88))
                    Spacer()
                }
                .padding(.bottom, 14)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        categoryContent
                    }
                    .padding(.bottom, 4)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 640, height: 540)
        .background(Color(red: 0.94, green: 0.94, blue: 0.96))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .environment(\.colorScheme, .light)
    }

    @ViewBuilder
    private var categoryContent: some View {
        switch nav.category {
        case .overview:
            statsCard
        case .presets:
            presetsCard
        case .health:
            sedentaryCard
            bedtimeCard
        case .appearance:
            appearanceCard
            reminderCard
        case .railAppearance:
            railAppearanceCard
            railBehaviorCard
        case .countdown:
            countdownCard
        }
    }

    /// 左上角苹果式关闭钮：红色圆钮，悬停显示 ×（macOS 红绿灯）
    private var closeButton: some View {
        Button {
            focus.settingsVisible = false
        } label: {
            ZStack {
                Circle()
                    .fill(Color(red: 1.0, green: 0.37, blue: 0.34))
                    .overlay(
                        Circle().stroke(Color.black.opacity(0.12),
                                        lineWidth: 0.5)
                    )
                    .frame(width: 12, height: 12)
                if closeHover.value {
                    Image(systemName: "xmark")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(Color.black.opacity(0.55))
                }
            }
            .frame(width: 20, height: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { closeHover.set($0) }
        .help(lang.t("关闭设置", "Close Settings"))
    }

    /// 分类栏分组标题（专注面板 / 侧边面板）
    private func categoryGroupHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(Color.black.opacity(0.40))
            .padding(.horizontal, 10)
            .padding(.bottom, 2)
    }

    /// 分类栏单项按钮
    private func categoryButton(_ cat: SettingsCategory) -> some View {
        Button {
            nav.category = cat
        } label: {
            HStack(spacing: 9) {
                Image(systemName: cat.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 20)
                Text(cat.title(lang))
                    .font(.system(size: 13.5,
                                  weight: nav.category == cat
                                      ? .semibold : .regular))
                Spacer()
            }
            .foregroundStyle(nav.category == cat
                             ? Color.white
                             : Color.black.opacity(0.78))
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(nav.category == cat
                          ? Color(red: 0.16, green: 0.68, blue: 0.32)
                          : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8,
                                           style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var railAppearanceCard: some View {
        // 侧边外观：竖栏透明度（实时预览）+ 恢复默认
        settingsCard(title: lang.t("侧边栏", "Side Rail")) {
            SettingsSliderRow(
                title: lang.t("侧边栏透明度", "Rail Opacity"),
                note: lang.t("实时生效，越低越透明，能透出后面的桌面",
                             "Applies live — lower is more transparent"),
                valueText: "\(Int((store.railOpacity * 100).rounded()))%",
                value: $store.railOpacity,
                range: 0.30...1.0
            )
            Divider()
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(lang.t("恢复默认", "Restore Default"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.black.opacity(0.85))
                    Text(lang.t("透明度回到 100%（默认外观）",
                                "Opacity back to 100% (the default look)"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.black.opacity(0.45))
                }
                Spacer()
                Button {
                    store.resetRailOpacity()
                } label: {
                    Text(lang.t("恢复默认", "Restore Default"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.75))
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(Capsule().fill(Color.black.opacity(0.05)))
                        .overlay(Capsule().stroke(Color.black.opacity(0.10),
                                                  lineWidth: 1))
                }
                .buttonStyle(PressableButtonStyle())
                .disabled(abs(store.railOpacity
                              - Store.defaultRailOpacity) < 0.001)
                .opacity(abs(store.railOpacity
                             - Store.defaultRailOpacity) < 0.001 ? 0.45 : 1)
            }
            .padding(.vertical, 10)
        }
    }

    private var railBehaviorCard: some View {
        // 侧边行为与通用：自动隐藏 / 贴边方向 / 语言 / 开机自启
        // （全部复用已有绑定，菜单栏入口保留）
        settingsCard(title: lang.t("行为与通用", "Behavior & General")) {
            SettingsToggleRow(
                title: lang.t("自动隐藏", "Auto-Hide"),
                note: lang.t("离开 4 秒收成贴边细条，碰屏幕极边缘唤起",
                             "Collapses after 4s away; touch the screen edge to wake"),
                isOn: $store.autoHide
            )
            Divider()
            segmentedRow(
                title: lang.t("贴边方向", "Stick To"),
                note: lang.t("竖栏贴在屏幕左侧还是右侧",
                             "Which screen edge the rail sticks to")
            ) {
                Picker("", selection: $store.side) {
                    Text(lang.t("贴在左侧", "Left")).tag(RailSide.left)
                    Text(lang.t("贴在右侧", "Right")).tag(RailSide.right)
                }
            }
            Divider()
            segmentedRow(
                title: lang.t("语言", "Language"),
                note: lang.t("界面语言，默认跟随系统",
                             "Interface language; follows the system by default")
            ) {
                Picker("", selection: $lang.preference) {
                    Text(lang.t("跟随系统", "Follow System"))
                        .tag(LanguagePreference.system)
                    Text("中文").tag(LanguagePreference.zh)
                    Text("English").tag(LanguagePreference.en)
                }
            }
            Divider()
            SettingsToggleRow(
                title: lang.t("开机自启", "Launch at Login"),
                note: lang.t("登录 Mac 时自动打开浮岛",
                             "Open Islet automatically when you log in"),
                isOn: Binding(
                    get: { loginState.value },
                    set: { setLaunchAtLogin($0) }
                )
            )
        }
        .onAppear { syncLoginState() }
    }

    /// 分段选择行（标题 + 说明 + segmented Picker）
    private func segmentedRow<Content: View>(
        title: String,
        note: String,
        @ViewBuilder picker: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.black.opacity(0.85))
            Text(note)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.black.opacity(0.45))
            picker()
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.top, 4)
        }
        .padding(.vertical, 10)
    }

    /// 开机自启状态与系统同步（复用菜单栏同一 SMAppService 实现）
    private func syncLoginState() {
        loginState.set(SMAppService.mainApp.status == .enabled)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = lang.t("开机自启设置失败",
                                       "Couldn't set Launch at Login")
            alert.informativeText = lang.t(
                "请把「浮岛」移到「应用程序」文件夹后再试。",
                "Move Islet to the Applications folder and try again.")
            alert.runModal()
        }
        syncLoginState()
    }

    private var statsCard: some View {
        // 专注统计
        settingsCard(title: lang.t("专注统计", "Focus Stats")) {
            statsContent
                .padding(.vertical, 10)
        }
    }

    private var presetsCard: some View {
        // 专注预设：多项预设事项及时间，可增删改、一键开始
        settingsCard(title: lang.t("专注预设", "Focus Presets")) {
            presetsContent
                .padding(.vertical, 6)
        }
    }

    private var countdownCard: some View {
        // 按天倒计时：添加后显示在侧边栏最底部，未添加不显示
        settingsCard(title: lang.t("倒计时", "Countdown")) {
            countdownContent
                .padding(.vertical, 6)
        }
    }

    private var sedentaryCard: some View {
        // 久坐提醒（默认开启，独立于专注，后台监测）
        settingsCard(title: lang.t("久坐提醒", "Sedentary Reminder")) {
            SettingsToggleRow(
                title: lang.t("久坐提醒", "Sedentary Reminder"),
                note: lang.t("默认开启，不用打开专注也会提醒；离开休息后重新计时",
                             "On by default — reminds you even without Focus; resets after a break away"),
                isOn: $health.sedentaryEnabled
            )
            Divider()
            SettingsStepperRow(
                title: lang.t("持续专注时长", "Continuous Focus"),
                note: lang.t("连续操作达到此时长，提示起身活动",
                             "After focusing this long, get up and move"),
                valueText: lang.t("\(focus.sedentaryMinutes) 分钟",
                                  "\(focus.sedentaryMinutes) min"),
                onMinus: {
                    focus.sedentaryMinutes = max(1, focus.sedentaryMinutes - 1)
                },
                onPlus: {
                    focus.sedentaryMinutes = min(240, focus.sedentaryMinutes + 1)
                }
            )
            Divider()
            SettingsStepperRow(
                title: lang.t("休息时长", "Break Length"),
                note: lang.t("饮水、伸展、远眺，让眼睛歇一歇",
                             "Water, stretch, look far — rest your eyes"),
                valueText: lang.t("\(focus.restMinutes) 分钟",
                                  "\(focus.restMinutes) min"),
                onMinus: {
                    focus.restMinutes = max(1, focus.restMinutes - 1)
                },
                onPlus: {
                    focus.restMinutes = min(60, focus.restMinutes + 1)
                }
            )
            Divider()
            SettingsStepperRow(
                title: lang.t("离开判定阈值", "Away Threshold"),
                note: lang.t("空闲超过此时长，即视为离席，专注计时归零",
                             "Idle longer than this counts as away; the timer resets"),
                valueText: lang.t("\(focus.awayThresholdSeconds) 秒",
                                  "\(focus.awayThresholdSeconds)s"),
                onMinus: {
                    focus.awayThresholdSeconds =
                        max(10, focus.awayThresholdSeconds - 10)
                },
                onPlus: {
                    focus.awayThresholdSeconds =
                        min(3600, focus.awayThresholdSeconds + 10)
                }
            )
        }
    }

    private var bedtimeCard: some View {
        // 睡觉提醒（默认开启，默认 23:00，独立于专注）
        settingsCard(title: lang.t("睡觉提醒", "Bedtime Reminder")) {
            SettingsToggleRow(
                title: lang.t("睡觉提醒", "Bedtime Reminder"),
                note: lang.t("默认开启，到点提醒休息；仍在用电脑则 30 分钟后再提醒一次",
                             "On by default; if you're still up, one more nudge 30 minutes later"),
                isOn: $health.bedtimeEnabled
            )
            Divider()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(lang.t("提醒时间", "Reminder Time"))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color.black.opacity(0.85))
                    Text(lang.t("每晚到这个时间提醒睡觉",
                                "Reminds you to sleep at this time each night"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.black.opacity(0.45))
                }
                Spacer()
                DatePicker(
                    "",
                    selection: Binding(
                        get: { health.bedtimeDate },
                        set: { health.bedtimeDate = $0 }),
                    displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .environment(\.locale,
                                 Locale(identifier: lang.isChinese
                                        ? "zh_CN" : "en_US"))
            }
            .padding(.vertical, 10)
        }
    }

    private var appearanceCard: some View {
        // 外观
        settingsCard(title: lang.t("外观", "Appearance")) {
            SettingsSliderRow(
                title: lang.t("面板通透度", "Panel Opacity"),
                note: lang.t("越低越轻盈，能透出后面的桌面",
                             "Lower is lighter, letting the desktop show through"),
                valueText: "\(Int((focus.opacity * 100).rounded()))%",
                value: $focus.opacity,
                range: 0.30...1.0
            )
            Divider()
            SettingsSliderRow(
                title: lang.t("面板宽度", "Panel Width"),
                note: lang.t("窄则克制不占地，宽则行文更舒展",
                             "Narrower is discreet; wider gives text room to breathe"),
                valueText: "\(Int(focus.barWidth.rounded()))",
                value: $focus.barWidth,
                range: 900...1800
            )
            Divider()
            SettingsSliderRow(
                title: lang.t("显示比例", "Display Scale"),
                note: lang.t("文字与表盘同步缩放，久看不费眼",
                             "Text and dials scale together, easy on the eyes"),
                valueText: "\(Int((focus.scale * 100).rounded()))%",
                value: $focus.scale,
                range: 0.7...1.4
            )
        }
    }

    private var reminderCard: some View {
        // 提醒方式
        settingsCard(title: lang.t("提醒方式", "Reminder Style")) {
            VStack(alignment: .leading, spacing: 6) {
                Text(lang.t("到点怎么提醒我", "How to remind me"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.85))
                Text(lang.t("四种方式，按你的节奏选", "Four styles — pick your rhythm"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.black.opacity(0.45))
                Picker("", selection: $focus.reminderMode) {
                    ForEach(ReminderMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.top, 4)
            }
            .padding(.vertical, 10)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text(lang.t("全屏背景", "Full-Screen Background"))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.85))
                Text(lang.t("到点全屏时的画面氛围", "The mood of the full-screen reminder"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.black.opacity(0.45))
                HStack(spacing: 12) {
                    ForEach(FullscreenTheme.allCases, id: \.self) { theme in
                        Button {
                            focus.fullscreenTheme = theme
                        } label: {
                            VStack(spacing: 6) {
                                RoundedRectangle(cornerRadius: 10,
                                                 style: .continuous)
                                    .fill(LinearGradient(
                                        colors: theme.gradientColors,
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing))
                                    .frame(width: 76, height: 48)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10,
                                                         style: .continuous)
                                            .stroke(focus.fullscreenTheme == theme
                                                    ? Color(red: 0.16,
                                                            green: 0.68,
                                                            blue: 0.32)
                                                    : Color.black.opacity(0.10),
                                                    lineWidth: focus.fullscreenTheme
                                                        == theme ? 2.5 : 1)
                                    )
                                Text(theme.displayName)
                                    .font(.system(size: 12,
                                                  weight: focus.fullscreenTheme
                                                      == theme
                                                      ? .semibold : .regular))
                                    .foregroundStyle(Color.black.opacity(0.75))
                            }
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
                .padding(.top, 4)
            }
            .padding(.vertical, 10)
        }
    }

    // MARK: 统计内容

    private var statsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 指标格：今日完成与顶栏徽章同源（completedCount），保证一致
            HStack(spacing: 10) {
                statMetric(value: "\(focus.completedCount)",
                           label: lang.t("今日完成", "Done Today"))
                statMetric(value: focus.todayFocusMinutesText,
                           label: lang.t("今日专注", "Today"))
                statMetric(value: focus.weekFocusMinutesText,
                           label: lang.t("本周专注", "This Week"))
                statMetric(value: focus.totalFocusMinutesText,
                           label: lang.t("累计 \(focus.totalCompletedCount) 次",
                                         "\(focus.totalCompletedCount) total"))
            }

            // 最近 7 天柱状图（纯 SwiftUI）
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Array(focus.last7DaysMinutes.enumerated()),
                        id: \.offset) { _, day in
                    VStack(spacing: 5) {
                        Text(day.minutes >= 1
                             ? "\(Int(day.minutes.rounded()))" : "")
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(Color.black.opacity(0.45))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color(red: 0.16, green: 0.68, blue: 0.32)
                                .opacity(Calendar.current.isDateInToday(day.date)
                                         ? 1 : 0.45))
                            .frame(width: 26,
                                   height: max(3, 60 * day.minutes / focus.last7DaysMaxMinutes))
                        Text(weekdayLabel(day.date))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.black.opacity(0.50))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 104, alignment: .bottom)

            // 按事项汇总 Top
            if focus.topTasks.isEmpty {
                Text(lang.t("还没有专注记录，完成一次专注后这里会出现统计。",
                            "No focus sessions yet — finish one and stats will appear here."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.black.opacity(0.45))
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(lang.t("事项汇总", "By Task"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.55))
                    ForEach(Array(focus.topTasks.enumerated()),
                            id: \.offset) { _, item in
                        HStack {
                            Text(item.task)
                                .font(.system(size: 13))
                                .foregroundStyle(Color.black.opacity(0.85))
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            Text(lang.t("\(item.count) 次 · \(item.minutesText)",
                                        "\(item.count)× · \(item.minutesText)"))
                                .font(.system(size: 12))
                                .monospacedDigit()
                                .foregroundStyle(Color.black.opacity(0.50))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }
        }
    }

    private func statMetric(value: String, label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.black.opacity(0.88))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.black.opacity(0.45))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.black.opacity(0.04)))
    }

    private func weekdayLabel(_ date: Date) -> String {
        let weekday = Calendar.current.component(.weekday, from: date)
        let zh = ["日", "一", "二", "三", "四", "五", "六"]
        let en = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let index = min(max(weekday - 1, 0), 6)
        return lang.t(zh[index], en[index])
    }

    // MARK: 倒计时内容

    private var countdownContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 当前状态一行：已添加显示项目与天数，未添加说明去向
            if let item = countdown.item, let days = countdown.daysRemaining {
                Text(lang.t("侧边栏底部显示中：\(item.name) · \(countdownDaysText(days))",
                            "Showing at the rail's bottom: \(item.name) · \(countdownDaysText(days))"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.70))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.vertical, 8)
                Divider()
            }

            // 项目名称
            HStack(spacing: 10) {
                Text(lang.t("项目", "Project"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.70))
                    .frame(width: 44, alignment: .leading)
                TextField(
                    "",
                    text: $countdown.draftName,
                    prompt: Text(lang.t("项目名称，如：产品发布",
                                        "Project name, e.g. Product launch"))
                )
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.black.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading)
                .onSubmit { countdown.saveDraft() }
            }
            .padding(.vertical, 8)
            Divider()

            // 目标日期 + 保存 / 删除
            HStack(spacing: 10) {
                Text(lang.t("日期", "Date"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.70))
                    .frame(width: 44, alignment: .leading)
                DatePicker("", selection: $countdown.draftDate,
                           displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .environment(\.locale,
                                 Locale(identifier: lang.isChinese
                                        ? "zh_CN" : "en_US"))
                Spacer()
                if countdown.hasCountdown {
                    Button {
                        countdown.delete()
                    } label: {
                        Text(lang.t("删除", "Delete"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Color(red: 0.85, green: 0.25,
                                                   blue: 0.25))
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(Capsule().fill(
                                Color(red: 0.85, green: 0.25, blue: 0.25)
                                    .opacity(0.08)))
                    }
                    .buttonStyle(PressableButtonStyle())
                    .help(lang.t("删除倒计时，侧边栏底部不再显示",
                                 "Delete the countdown; the rail bottom clears"))
                }
                Button {
                    countdown.saveDraft()
                } label: {
                    Text(countdown.hasCountdown
                         ? lang.t("保存", "Save")
                         : lang.t("添加", "Add"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Capsule().fill(
                            Color(red: 0.16, green: 0.68, blue: 0.32)
                                .opacity(countdown.canSaveDraft ? 1 : 0.35)))
                }
                .buttonStyle(PressableButtonStyle())
                .disabled(!countdown.canSaveDraft)
                .help(lang.t("保存后显示在侧边栏最底部",
                             "Shows at the bottom of the rail once saved"))
            }
            .padding(.vertical, 8)

            Text(lang.t("添加后侧边栏最下面显示大号天数与项目名；不添加则不显示。点侧边栏的倒计时可回来编辑。",
                        "Once added, big days + project name show at the rail's bottom; without one, nothing shows. Click it on the rail to edit."))
                .font(.system(size: 11.5))
                .foregroundStyle(Color.black.opacity(0.45))
                .padding(.bottom, 4)
        }
    }

    private func countdownDaysText(_ days: Int) -> String {
        if days == 0 { return lang.t("就是今天", "today") }
        if days > 0 {
            return lang.t("还剩 \(days) 天",
                          "\(days) \(days == 1 ? "day" : "days") left")
        }
        return lang.t("已过 \(abs(days)) 天",
                      "\(abs(days)) \(abs(days) == 1 ? "day" : "days") ago")
    }

    // MARK: 预设内容

    private var presetsContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(focus.presets) { preset in
                HStack(spacing: 10) {
                    TextField(
                        "",
                        text: Binding(
                            get: { focus.presetDisplayName(preset) },
                            set: { focus.updatePreset(id: preset.id, name: $0) }),
                        prompt: Text(lang.t("事项名", "Task name"))
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.85))
                    .frame(maxWidth: .infinity, alignment: .leading)

                    presetStepper(preset: preset)

                    Button {
                        focus.startPreset(preset)
                    } label: {
                        Text(lang.t("开始", "Start"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(Capsule().fill(
                                Color(red: 0.16, green: 0.68, blue: 0.32)))
                    }
                    .buttonStyle(PressableButtonStyle())
                    .help(lang.t("用这个预设开始专注",
                                 "Start focusing with this preset"))

                    Button {
                        focus.deletePreset(id: preset.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.black.opacity(0.45))
                            .frame(width: 28, height: 28)
                    }
                    .buttonStyle(PressableButtonStyle())
                    .help(lang.t("删除预设", "Delete preset"))
                }
                .padding(.vertical, 8)
                Divider()
            }

            // 新增预设
            HStack(spacing: 10) {
                TextField(
                    "",
                    text: $focus.presetDraftName,
                    prompt: Text(lang.t("新预设事项，如：写周报",
                                        "New preset, e.g. Weekly report"))
                )
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .foregroundStyle(Color.black.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading)
                .onSubmit { focus.addPresetFromDraft() }

                HStack(spacing: 8) {
                    presetStepButton(symbol: "minus") {
                        focus.presetDraftMinutes =
                            max(1, focus.presetDraftMinutes - 5)
                    }
                    Text(lang.t("\(focus.presetDraftMinutes) 分钟",
                                "\(focus.presetDraftMinutes) min"))
                        .font(.system(size: 13, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.black.opacity(0.85))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(minWidth: 52)
                    presetStepButton(symbol: "plus") {
                        focus.presetDraftMinutes =
                            min(180, focus.presetDraftMinutes + 5)
                    }
                }

                Button {
                    focus.addPresetFromDraft()
                } label: {
                    Text(lang.t("添加", "Add"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.85))
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Capsule().fill(Color.black.opacity(0.06)))
                        .overlay(Capsule().stroke(Color.black.opacity(0.10),
                                                  lineWidth: 1))
                }
                .buttonStyle(PressableButtonStyle())
            }
            .padding(.vertical, 8)

            Text(lang.t("预设也会出现在专注顶栏的列表按钮里，一键开始。",
                        "Presets also appear in the focus bar's list button for one-click start."))
                .font(.system(size: 11.5))
                .foregroundStyle(Color.black.opacity(0.45))
                .padding(.bottom, 4)
        }
    }

    private func presetStepper(preset: FocusPreset) -> some View {
        HStack(spacing: 8) {
            presetStepButton(symbol: "minus") {
                focus.updatePreset(id: preset.id, minutes: preset.minutes - 5)
            }
            Text(lang.t("\(preset.minutes) 分钟", "\(preset.minutes) min"))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.black.opacity(0.85))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 52)
            presetStepButton(symbol: "plus") {
                focus.updatePreset(id: preset.id, minutes: preset.minutes + 5)
            }
        }
    }

    private func presetStepButton(symbol: String,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.70))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.black.opacity(0.05)))
                .overlay(Circle().stroke(Color.black.opacity(0.10), lineWidth: 1))
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func settingsCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(Color.black.opacity(0.45))
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.black.opacity(0.05), lineWidth: 1)
            )
        }
    }
}

// MARK: - 到点提醒（全屏渐变 / 居中浮窗）

struct ReminderView: View {
    @ObservedObject var focus = FocusModel.shared
    @ObservedObject var lang = L10n.shared

    private var title: String {
        switch focus.reminderKind {
        case .focusDone: return lang.t("专注完成", "Focus Complete")
        case .napDone: return lang.t("小憩结束", "Nap Over")
        case .sedentary, .sedentaryBreak:
            return lang.t("起来活动一下", "Time to Move")
        case .bedtime: return lang.t("该休息了", "Time to Rest")
        case nil: return ""
        }
    }

    private var subtitle: String {
        switch focus.reminderKind {
        case .focusDone:
            return lang.t("这一件事告一段落，呼吸一下",
                          "That one thing is done — take a breath")
        case .napDone:
            return lang.t("休息好了，慢慢回到状态里",
                          "Rested and ready — ease back in")
        case .sedentary, .sedentaryBreak:
            return lang.t("饮水、伸展、远眺，让眼睛歇一歇",
                          "Water, stretch, look far — rest your eyes")
        case .bedtime:
            return lang.t("\(HealthReminderModel.shared.bedtimeText) 了，准备休息吧",
                          "It's \(HealthReminderModel.shared.bedtimeText) — time to wind down")
        case nil: return ""
        }
    }

    var body: some View {
        if focus.reminderMode == .fullscreen {
            fullscreenBody
        } else {
            floatingBody
        }
    }

    private var fullscreenBody: some View {
        let theme = focus.fullscreenTheme
        let foreground = theme.isLight ? Color.black.opacity(0.85) : Color.white
        return Button {
            focus.dismissReminder()
        } label: {
            ZStack {
                LinearGradient(colors: theme.gradientColors,
                               startPoint: .topLeading,
                               endPoint: .bottomTrailing)
                    .ignoresSafeArea()
                VStack(spacing: 18) {
                    Text(title)
                        .font(.system(size: 56, weight: .semibold))
                        .foregroundStyle(foreground)
                    Text(subtitle)
                        .font(.system(size: 20))
                        .foregroundStyle(foreground.opacity(0.80))
                    if focus.restRemainingSeconds > 0 {
                        Text(focus.restRemainingText)
                            .font(.system(size: 64, weight: .light))
                            .monospacedDigit()
                            .foregroundStyle(foreground)
                    }
                    Text(lang.t("点任意处关闭", "Click anywhere to dismiss"))
                        .font(.system(size: 13))
                        .foregroundStyle(foreground.opacity(0.55))
                        .padding(.top, 10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var floatingBody: some View {
        VStack(spacing: 14) {
            Text(title)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.88))
            Text(subtitle)
                .font(.system(size: 14))
                .foregroundStyle(Color.black.opacity(0.55))
                .multilineTextAlignment(.center)
            if focus.restRemainingSeconds > 0 {
                Text(focus.restRemainingText)
                    .font(.system(size: 40, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(Color.black.opacity(0.85))
            }
            if focus.reminderKind == .bedtime {
                Button {
                    focus.dismissReminder()
                    Store.shared.popover = .breathing
                } label: {
                    Text(lang.t("呼吸放松一下", "Breathe and Unwind"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(red: 0.16, green: 0.68, blue: 0.32))
                        .padding(.horizontal, 28)
                        .frame(height: 38)
                        .background(Capsule().fill(
                            Color(red: 0.16, green: 0.68, blue: 0.32).opacity(0.10)))
                }
                .buttonStyle(PressableButtonStyle())
                .padding(.top, 4)
            }
            Button {
                focus.dismissReminder()
            } label: {
                Text(lang.t("知道了", "Got It"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .frame(height: 38)
                    .background(Capsule().fill(Color(red: 0.16, green: 0.68, blue: 0.32)))
            }
            .buttonStyle(PressableButtonStyle())
            .padding(.top, 4)
        }
        .padding(32)
        .frame(width: 360)
        .background(
            ZStack {
                LightBlur()
                Color.white.opacity(0.96)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
        .environment(\.colorScheme, .light)
    }
}


// MARK: - App 代理：侧边竖栏 + 弹出面板 + 顶部专注条 + 菜单栏

/// 可成为 key 窗口的面板（弹出面板里要输入文字）
final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var railPanel: NSPanel!
    private var popoverPanel: NSPanel!
    private var focusPanel: KeyablePanel!
    private var settingsPanel: KeyablePanel!
    private var reminderPanel: KeyablePanel!
    private var breathingPanel: KeyablePanel!
    private var statusItem: NSStatusItem!
    private let store = Store.shared
    private let focus = FocusModel.shared
    private let breathing = BreathingModel.shared
    private var cancellables: Set<AnyCancellable> = []
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private var mouseMonitors: [Any] = []
    private var snapWorkItem: DispatchWorkItem?
    private var hideWorkItem: DispatchWorkItem?
    private var edgeWorkItem: DispatchWorkItem?
    /// 竖栏是否已收起为贴边细条
    private var isCollapsed = false
    /// 上一次鼠标是否在竖栏/弹出面板内（用于判断"离开"这一刻）
    private var mouseWasInside = false
    /// 程序化调整 frame 时置真，避免 didMove 吸附逻辑误触发
    private var isAdjustingFrame = false
    /// 强制收回/启动收起后置真：鼠标还停在贴边保活区内时不因移动唤起，
    /// 离开保活区后清除；或先离开极边缘再贴极边缘（≤2pt）停留也可唤起
    private var suppressZoneWake = false
    /// 强制收回后鼠标是否已离开极边缘（离开后再碰极边缘才唤起）
    private var edgeWakeArmed = false
    /// 栏外点击的按下位置/时间（区分点击与拖拽：拖放应用时不强制收回）
    private var outsideClickDownLocation: NSPoint?
    private var outsideClickDownTime: TimeInterval = 0

    private let railYRatioKey = "deskIsland.railCenterYRatio"
    private let edgeMargin: CGFloat = 10

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupRailPanel()
        setupPopoverPanel()
        setupFocusPanel()
        setupSettingsPanel()
        setupReminderPanel()
        setupBreathingPanel()
        setupStatusItem()
        observeState()
        installOutsideClickMonitor()
        installEscMonitor()
        installMouseMonitors()
        // 久坐 + 睡觉提醒默认开启，启动即后台监测（独立于专注）
        HealthReminderModel.shared.start()
        // 启动直接收起只露贴边细条，不挡桌面文件；
        // 唤出靠贴极边缘停留，或菜单栏「显示竖栏」
        if store.autoHide {
            suppressZoneWake = true
            edgeWakeArmed = !mouseIsAtScreenEdge()
        }
    }

    // MARK: 状态观察

    private func observeState() {
        // 顶部专注条展开/收起（竖栏专注按钮、菜单栏、减号按钮）
        focus.$barVisible
            .receive(on: DispatchQueue.main)
            .sink { [weak self] visible in
                guard let self else { return }
                if visible {
                    self.positionFocusPanel()
                    // 专注条在桌面层：只在该层内显示并成为 key 以便输入，
                    // 不激活应用、不抢到普通窗口之上，以免挡住其他窗口。
                    self.focusPanel.order(.below, relativeTo: 0)
                    self.focusPanel.makeKey()
                } else {
                    self.focusPanel.orderOut(nil)
                }
            }
            .store(in: &cancellables)

        // 外观设置变化（通透度走视图，宽度/比例需重排顶栏）
        focus.$barWidth
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.positionFocusPanel() }
            .store(in: &cancellables)
        focus.$scale
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.positionFocusPanel() }
            .store(in: &cancellables)

        // 设置面板开关
        focus.$settingsVisible
            .receive(on: DispatchQueue.main)
            .sink { [weak self] visible in
                guard let self else { return }
                if visible {
                    self.positionSettingsPanel()
                    NSApp.activate(ignoringOtherApps: true)
                    self.settingsPanel.makeKeyAndOrderFront(nil)
                } else {
                    self.settingsPanel.orderOut(nil)
                }
            }
            .store(in: &cancellables)

        // 到点提醒（全屏/浮窗）
        focus.$reminderKind
            .receive(on: DispatchQueue.main)
            .sink { [weak self] kind in
                guard let self else { return }
                if kind != nil {
                    self.positionReminderPanel()
                    NSApp.activate(ignoringOtherApps: true)
                    self.reminderPanel.makeKeyAndOrderFront(nil)
                } else {
                    self.reminderPanel.orderOut(nil)
                }
            }
            .store(in: &cancellables)

        // 提醒方式「仅图标」：闪烁菜单栏图标
        NotificationCenter.default.publisher(for: .deskIslandFlashIcon)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.flashStatusIcon() }
            .store(in: &cancellables)

        // 全屏呼吸开关：铺满主屏（含菜单栏/程序坞区域），结束回到竖栏
        breathing.$isFullscreen
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] fullscreen in
                guard let self else { return }
                if fullscreen {
                    self.cancelHide()
                    if let screen = NSScreen.main {
                        self.breathingPanel.setFrame(screen.frame, display: false)
                    }
                    NSApp.activate(ignoringOtherApps: true)
                    self.breathingPanel.makeKeyAndOrderFront(nil)
                } else {
                    self.breathingPanel.orderOut(nil)
                    self.expandRail()
                    if self.store.autoHide && !self.mouseIsInside() {
                        self.scheduleHide(after: 6)
                    }
                }
            }
            .store(in: &cancellables)

        // 弹出面板开关
        store.$popover
            .receive(on: DispatchQueue.main)
            .sink { [weak self] popover in
                guard let self else { return }
                if popover == nil {
                    self.popoverPanel.orderOut(nil)
                    self.mouseWasInside = self.mouseIsInside()
                    if self.store.autoHide && !self.mouseWasInside
                        && !self.breathing.isFullscreen {
                        self.scheduleHide(after: 4)
                    }
                } else {
                    self.cancelHide()
                    self.expandRail()
                    self.positionPopoverPanel()
                    self.popoverPanel.makeKeyAndOrderFront(nil)
                }
            }
            .store(in: &cancellables)

        // 自动隐藏开关：关掉常驻显示，打开后鼠标不在栏上则开始计时
        store.$autoHide
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    if !self.mouseIsInside() && self.store.popover == nil {
                        self.scheduleHide(after: 4)
                    }
                } else {
                    self.cancelHide()
                    self.expandRail()
                }
            }
            .store(in: &cancellables)

        // 倒计时添加/删除：竖栏高度增减 64pt（网格均布不受影响），
        // 保持垂直中心位置重新定位（收起态细条同步变高/变矮）
        CountdownModel.shared.$item
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                // 收起态不做动画，避免细条先闪到展开位再滑回
                self.positionRailPanel(animated: !self.isCollapsed)
            }
            .store(in: &cancellables)

        // 贴左/贴右切换
        store.$side
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.isCollapsed = false
                self.store.setRailCollapsed(false)
                self.positionRailPanel(animated: true)
                if self.store.popover != nil {
                    self.positionPopoverPanel()
                }
            }
            .store(in: &cancellables)

        // 竖栏拖动后吸附回边缘
        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification,
                                             object: railPanel)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, !self.isAdjustingFrame else { return }
                self.snapWorkItem?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    self?.snapRailToEdge()
                }
                self.snapWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
            }
            .store(in: &cancellables)
    }

    /// 栏外点击：关闭弹出面板；无弹出面板时立即强制收回竖栏（不等 4 秒）。
    /// 以「按下+松开位置接近」判定为点击，拖拽（如从访达拖应用来添加）不收回。
    private func installOutsideClickMonitor() {
        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown,
                       .leftMouseUp, .rightMouseUp]
        ) { [weak self] event in
            guard let self else { return }
            let location = NSEvent.mouseLocation
            // 收起时只有贴边细条本身算栏上；展开态区域（右侧桌面文件处）
            // 点击不唤起竖栏。展开时展开态 frame 与实际 frame 基本一致。
            let onRail = self.railPanel.frame.contains(location)
                || (!self.isCollapsed
                    && self.expandedRailFrame().contains(location))
            let onPopover = self.store.popover != nil
                && self.popoverPanel.frame.contains(location)
            if event.type == .leftMouseDown || event.type == .rightMouseDown {
                if self.store.popover != nil, !onPopover, !onRail {
                    self.store.popover = nil
                }
                self.outsideClickDownLocation =
                    (onRail || onPopover) ? nil : location
                self.outsideClickDownTime = event.timestamp
            } else {
                defer { self.outsideClickDownLocation = nil }
                guard let down = self.outsideClickDownLocation,
                      !onRail, !onPopover,
                      hypot(location.x - down.x, location.y - down.y) < 6,
                      event.timestamp - self.outsideClickDownTime < 0.6
                else { return }
                self.forceCollapseRail()
            }
        }
    }

    /// 点击栏外强制收回：绕过贴边保活区判定（点屏幕右侧也立即收），
    /// 但自动隐藏关、弹出面板打开、全屏呼吸中时不收回。
    private func forceCollapseRail() {
        guard store.autoHide, !isCollapsed, store.popover == nil,
              !breathing.isFullscreen else { return }
        suppressZoneWake = true
        edgeWakeArmed = !mouseIsAtScreenEdge()
        collapseRail(force: true)
    }

    // MARK: 竖栏面板

    private func setupRailPanel() {
        railPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0,
                                width: Design.railWidth, height: store.railHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // 贴在桌面图标层之上、普通窗口之下：像系统小组件一样安静待在壁纸上
        railPanel.level = NSWindow.Level(
            rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
        )
        railPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        railPanel.isOpaque = false
        railPanel.backgroundColor = .clear
        railPanel.hasShadow = true
        railPanel.isMovableByWindowBackground = true
        railPanel.hidesOnDeactivate = false
        railPanel.contentView = NSHostingView(
            rootView: RailRootView().environmentObject(store)
        )
        // 自动隐藏开时启动即收起（只露细条），不先展开挡桌面
        if store.autoHide {
            isCollapsed = true
            store.setRailCollapsed(true)
        }
        positionRailPanel(animated: false)
        railPanel.orderFrontRegardless()
    }

    /// 当前屏幕可见区域（已避开菜单栏与程序坞）
    private func visibleFrame() -> NSRect {
        (railPanel?.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    /// 竖栏展开态在屏幕上的 frame（收起时也按展开位置计算，供弹出面板定位）
    private func expandedRailFrame() -> NSRect {
        let visible = visibleFrame()
        let height = railPanel.frame.height
        let x = store.side == .right
            ? visible.maxX - Design.railWidth - edgeMargin
            : visible.minX + edgeMargin
        return NSRect(x: x, y: railPanel.frame.origin.y,
                      width: Design.railWidth, height: height)
    }

    /// 收起态 frame：窗口滑向屏幕外，只露出约 10pt 贴边细条
    private func collapsedRailFrame() -> NSRect {
        let visible = visibleFrame()
        var frame = expandedRailFrame()
        if store.side == .right {
            frame.origin.x = visible.maxX - Design.collapsedVisibleWidth
        } else {
            frame.origin.x = visible.minX - Design.railWidth
                + Design.collapsedVisibleWidth
        }
        return frame
    }

    private func positionRailPanel(animated: Bool) {
        let visible = visibleFrame()
        // 高度按内容精确计算（天气 + 14 应用在两条白线间均布 + 功能区
        // + 可选倒计时区 64），不留底部空白；未添加倒计时不预留高度；
        // 屏幕较矮时压缩到可见高度内，网格行距/图标自适应
        let height = min(Design.railIdealHeight(
                            hasCountdown: CountdownModel.shared.hasCountdown),
                         visible.height - 16)
        if abs(store.railHeight - height) > 0.5 {
            store.railHeight = height
        }
        let ratio = UserDefaults.standard.object(forKey: railYRatioKey) as? Double ?? 0.5
        let centerY = visible.minY + visible.height * CGFloat(ratio)
        let y = min(max(centerY - height / 2, visible.minY + 8),
                    visible.maxY - height - 8)
        // 先把窗口放到展开位置，再按收起状态决定最终 frame
        setRailFrame(NSRect(x: expandedRailFrame().origin.x, y: y,
                            width: Design.railWidth, height: height),
                     animated: false)
        if isCollapsed {
            setRailFrame(collapsedRailFrame(), animated: animated)
        } else if animated {
            setRailFrame(expandedRailFrame(), animated: true)
        }
    }

    // MARK: 自动隐藏（鼠标停留常显，离开 4 秒收起，碰边缘唤起）

    /// 鼠标是否在保活区内：竖栏（展开态或收起细条）、弹出面板，
    /// 或贴边一侧的边缘区（右贴边时距屏幕右缘 140pt 内，左贴边对称）。
    /// 在保活区内绝不自动隐藏——鼠标在屏幕右侧点动时栏必须稳稳显示。
    /// 每次都用 NSEvent.mouseLocation 实时判定，不依赖 hover/tracking 状态，
    /// 因此点击、展开/收起后 tracking 失效也不会误隐藏。
    private func mouseIsInside() -> Bool {
        guard railPanel != nil, railPanel.isVisible else { return false }
        let location = NSEvent.mouseLocation
        if railPanel.frame.contains(location) { return true }
        if store.popover != nil, popoverPanel.frame.contains(location) {
            return true
        }
        guard let screen = railPanel.screen ?? NSScreen.main else {
            return false
        }
        if store.side == .right {
            return location.x >= screen.frame.maxX - 140
        } else {
            return location.x <= screen.frame.minX + 140
        }
    }

    /// 鼠标是否真正贴到贴边一侧的屏幕极边缘（距边缘 ≤2pt，y 在可见区域内）。
    /// 这是收起状态下唯一的鼠标唤起路径（还需停留约 0.25 秒确认）。
    private func mouseIsAtScreenEdge() -> Bool {
        guard let screen = railPanel?.screen ?? NSScreen.main else { return false }
        let location = NSEvent.mouseLocation
        let visible = screen.visibleFrame
        guard location.y >= visible.minY, location.y <= visible.maxY else {
            return false
        }
        if store.side == .right {
            return location.x >= screen.frame.maxX - 2
        } else {
            return location.x <= screen.frame.minX + 2
        }
    }

    private func installMouseMonitors() {
        let moved: (NSEvent) -> Void = { [weak self] _ in
            self?.handleMouseMoved()
        }
        // 移动/拖拽/滚轮都算活动：拖放应用到竖栏时鼠标事件是 dragged 而非
        // moved，漏掉它会在拖放途中误判离开并开始隐藏计时
        let moveMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged,
                                               .rightMouseDragged, .scrollWheel]
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: moveMask, handler: moved) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: moveMask,
            handler: { event in moved(event); return event }) {
            mouseMonitors.append(local)
        }
        // 按下与松开（拖放落点）都重置计时
        let clicked: (NSEvent) -> Void = { [weak self] _ in
            self?.handleMouseClicked()
        }
        let clickMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown,
                                                .leftMouseUp, .rightMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: clickMask, handler: clicked) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(
            matching: clickMask,
            handler: { event in clicked(event); return event }) {
            mouseMonitors.append(local)
        }
    }

    private func handleMouseMoved() {
        guard railPanel != nil, railPanel.isVisible else { return }
        let inside = mouseIsInside()
        if isCollapsed {
            // 收起状态下唯一的鼠标唤起路径：真正贴到极边缘（≤2pt）
            // 并停留约 0.25 秒。保活区（140pt）内移动、一般活动监听
            // 都不得唤起已收起的栏，以免没碰就跳出挡桌面文件。
            if suppressZoneWake && !inside {
                // 强制收回后已离开保活区：解除抑制，之后贴极边缘正常唤起
                suppressZoneWake = false
            }
            if mouseIsAtScreenEdge() {
                if suppressZoneWake && !edgeWakeArmed {
                    // 强制收回时鼠标正贴着极边缘：须先离开极边缘再回来，
                    // 否则收回后立刻又被唤起
                    cancelEdgeWake()
                } else if edgeWorkItem == nil {
                    let work = DispatchWorkItem { [weak self] in
                        guard let self else { return }
                        self.edgeWorkItem = nil
                        if self.isCollapsed && self.mouseIsAtScreenEdge() {
                            self.expandRail()
                            if !self.mouseIsInside() && self.store.popover == nil {
                                self.scheduleHide(after: 4)
                            }
                        }
                    }
                    edgeWorkItem = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25,
                                                  execute: work)
                }
            } else {
                // 离开极边缘：取消停留确认，并重新武装强制收回后的唤起
                cancelEdgeWake()
                edgeWakeArmed = true
            }
            mouseWasInside = inside
            return
        }
        if inside {
            // 展开状态下鼠标在保活区内：绝不隐藏（右侧点动时栏稳稳显示）。
            // 已稳定在栏内时直接返回，不反复取消计时/触碰状态。
            if mouseWasInside, hideWorkItem == nil {
                return
            }
            cancelHide()
            cancelEdgeWake()
        } else if mouseWasInside, store.autoHide, store.popover == nil {
            // 鼠标刚离开保活区：开始 4 秒计时，到期收回
            scheduleHide(after: 4)
        }
        mouseWasInside = inside
    }

    private func handleMouseClicked() {
        guard railPanel != nil, railPanel.isVisible else { return }
        let location = NSEvent.mouseLocation
        // 同上：收起时点展开态区域（桌面文件）不唤起，只点细条本身展开
        let onRail = railPanel.frame.contains(location)
            || (!isCollapsed && expandedRailFrame().contains(location))
        let onPopover = store.popover != nil
            && popoverPanel.frame.contains(location)
        if onRail || onPopover {
            // 点竖栏本身/弹出面板不收回
            cancelHide()
            // 点收起的贴边细条本身也展开（expandRail 会清除强制收回抑制）
            if isCollapsed { expandRail() }
        }
        // 栏外点击由 installOutsideClickMonitor 在松开时强制收回，
        // 这里不再重置计时，避免与强制收回打架
    }

    private func scheduleHide(after seconds: TimeInterval) {
        cancelHide()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hideWorkItem = nil
            // 关键兜底：到期用 NSEvent.mouseLocation 二次检查鼠标实际位置，
            // 在竖栏/贴边边缘区内、弹出面板打开、全屏呼吸中或开关关掉都不隐藏；
            // 鼠标仍在保活区则重新计时，等它真正离开后再收起
            guard self.store.autoHide, self.store.popover == nil,
                  !self.breathing.isFullscreen,
                  !self.isCollapsed else { return }
            if self.mouseIsInside() {
                self.mouseWasInside = true
                self.scheduleHide(after: 4)
                return
            }
            self.collapseRail()
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func cancelHide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
    }

    private func cancelEdgeWake() {
        edgeWorkItem?.cancel()
        edgeWorkItem = nil
    }

    private func expandRail() {
        suppressZoneWake = false
        cancelHide()
        guard railPanel != nil else { return }
        if !railPanel.isVisible { railPanel.orderFrontRegardless() }
        guard isCollapsed else { return }
        isCollapsed = false
        store.setRailCollapsed(false)
        setRailFrame(expandedRailFrame(), animated: true, duration: 0.35)
    }

    private func collapseRail(force: Bool = false) {
        guard railPanel != nil, !isCollapsed else { return }
        // 最后一道防线：鼠标实际位置在保活区内、或有面板/全屏呼吸时绝不收起；
        // force（栏外点击强制收回）只绕过保活区，面板/呼吸保护保留
        guard (force || !mouseIsInside()), store.popover == nil,
              !breathing.isFullscreen else {
            if store.autoHide { scheduleHide(after: 4) }
            return
        }
        isCollapsed = true
        store.setRailCollapsed(true)
        setRailFrame(collapsedRailFrame(), animated: true, duration: 0.35)
    }

    /// 拖动结束后 x 吸附回边缘，y 夹回可见区域并持久化
    private func snapRailToEdge() {
        guard !isCollapsed else { return }
        let visible = visibleFrame()
        var frame = railPanel.frame
        if store.side == .right {
            frame.origin.x = visible.maxX - frame.width - edgeMargin
        } else {
            frame.origin.x = visible.minX + edgeMargin
        }
        frame.origin.y = min(max(frame.origin.y, visible.minY + 8),
                             visible.maxY - frame.height - 8)
        let ratio = Double((frame.midY - visible.minY) / visible.height)
        UserDefaults.standard.set(min(max(ratio, 0.05), 0.95), forKey: railYRatioKey)
        setRailFrame(frame, animated: true)
        if store.popover != nil {
            positionPopoverPanel()
        }
    }

    private func setRailFrame(_ frame: NSRect, animated: Bool,
                              duration: TimeInterval = 0.25) {
        // frame 没变不重设：避免阴影/玻璃材质被反复刷新闪烁
        if !animated,
           abs(railPanel.frame.origin.x - frame.origin.x) < 0.5,
           abs(railPanel.frame.origin.y - frame.origin.y) < 0.5,
           abs(railPanel.frame.width - frame.width) < 0.5,
           abs(railPanel.frame.height - frame.height) < 0.5 {
            return
        }
        isAdjustingFrame = true
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                railPanel.animator().setFrame(frame, display: true)
            } completionHandler: { [weak self] in
                self?.isAdjustingFrame = false
            }
        } else {
            railPanel.setFrame(frame, display: true)
            isAdjustingFrame = false
        }
    }

    // MARK: 弹出小面板

    private func setupPopoverPanel() {
        popoverPanel = KeyablePanel(
            contentRect: NSRect(origin: .zero, size: Design.popoverSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // 浮在普通窗口之上，保证点开就能看清和输入
        popoverPanel.level = .floating
        popoverPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        popoverPanel.isOpaque = false
        popoverPanel.backgroundColor = .clear
        popoverPanel.hasShadow = true
        popoverPanel.isMovableByWindowBackground = false
        popoverPanel.hidesOnDeactivate = false
        popoverPanel.contentView = NSHostingView(
            rootView: PopoverRootView().environmentObject(store)
        )
    }

    private func positionPopoverPanel() {
        let visible = visibleFrame()
        let glass = expandedRailFrame()
        let size = Design.popoverSize
        let x = store.side == .right
            ? glass.minX - size.width - 12
            : glass.maxX + 12
        let y = min(max(glass.midY - size.height / 2, visible.minY + 8),
                    visible.maxY - size.height - 8)
        popoverPanel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height),
                              display: false)
    }

    // MARK: 顶部专注条（移植「呼吸」：白色细长条贴在桌面层，不挡其他窗口）

    private func setupFocusPanel() {
        focusPanel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 1240, height: 84),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // 画面最底层：壁纸（desktopWindow）之上、桌面图标与所有普通窗口之下，
        // 像桌面小组件一样安静待着，绝不挡住其他应用窗口。
        // .nonactivatingPanel + canBecomeKey 保证桌面可见时仍可点击输入。
        focusPanel.level = NSWindow.Level(
            rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1
        )
        focusPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        focusPanel.isOpaque = false
        focusPanel.backgroundColor = .clear
        focusPanel.hasShadow = true
        focusPanel.isMovableByWindowBackground = true
        focusPanel.hidesOnDeactivate = false
        focusPanel.contentView = NSHostingView(rootView: FocusTopBarView())
        positionFocusPanel()
    }

    private func positionFocusPanel() {
        guard focusPanel != nil, let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        // 面板宽度设置真实作用；不超出屏幕可见宽
        let width = min(CGFloat(focus.barWidth), visible.width - 16)
        let height = 84 * CGFloat(focus.scale)
        let x = visible.midX - width / 2
        let y = visible.maxY - height - 8
        focusPanel.setFrame(NSRect(x: x, y: y, width: width, height: height),
                            display: false)
    }

    // MARK: 专注设置面板

    private func setupSettingsPanel() {
        settingsPanel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 540),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        settingsPanel.level = .floating
        settingsPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        settingsPanel.isOpaque = false
        settingsPanel.backgroundColor = .clear
        settingsPanel.hasShadow = true
        settingsPanel.isMovableByWindowBackground = true
        settingsPanel.hidesOnDeactivate = false
        settingsPanel.contentView = NSHostingView(rootView: FocusSettingsView())
    }

    private func positionSettingsPanel() {
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = NSSize(width: 640, height: min(540, visible.height - 16))
        let x = visible.midX - size.width / 2
        let y = visible.midY - size.height / 2
        settingsPanel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height),
                               display: false)
    }

    // MARK: 到点提醒面板（全屏 / 浮窗）

    private func setupReminderPanel() {
        reminderPanel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 280),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        reminderPanel.level = .screenSaver
        reminderPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        reminderPanel.isOpaque = false
        reminderPanel.backgroundColor = .clear
        reminderPanel.hasShadow = false
        reminderPanel.isMovableByWindowBackground = false
        reminderPanel.hidesOnDeactivate = false
        reminderPanel.contentView = NSHostingView(rootView: ReminderView())
    }

    private func positionReminderPanel() {
        guard let screen = NSScreen.main else { return }
        if focus.reminderMode == .fullscreen {
            reminderPanel.hasShadow = false
            reminderPanel.setFrame(screen.frame, display: false)
        } else {
            reminderPanel.hasShadow = true
            let visible = screen.visibleFrame
            let size = NSSize(width: 360, height: 300)
            let x = visible.midX - size.width / 2
            let y = visible.midY - size.height / 2
            reminderPanel.setFrame(
                NSRect(x: x, y: y, width: size.width, height: size.height),
                display: false)
        }
    }

    /// 提醒方式「仅图标」：菜单栏图标闪烁数次
    private func flashStatusIcon() {
        guard let button = statusItem?.button else { return }
        let original = button.image
        for step in 0..<8 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.45) {
                button.alphaValue = step % 2 == 0 ? 0.15 : 1.0
                if step == 7 {
                    button.alphaValue = 1.0
                    button.image = original
                }
            }
        }
    }

    // MARK: 全屏呼吸面板

    private func setupBreathingPanel() {
        breathingPanel = KeyablePanel(
            contentRect: NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 720),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // screenSaver 层级盖住菜单栏与程序坞；fullScreenAuxiliary 让它在
        // 其他应用全屏空间里也能出现，canJoinAllSpaces 跟随所有桌面
        breathingPanel.level = .screenSaver
        breathingPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary,
                                             .stationary, .ignoresCycle]
        breathingPanel.isOpaque = true
        breathingPanel.backgroundColor = .black
        breathingPanel.hasShadow = false
        breathingPanel.isMovableByWindowBackground = false
        breathingPanel.hidesOnDeactivate = false
        breathingPanel.contentView = NSHostingView(rootView: BreathingFullscreenView())
    }

    /// 全屏呼吸时 Esc 结束（停止并淡出声音，回到竖栏）
    private func installEscMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) {
            [weak self] event in
            guard let self, self.breathing.isFullscreen,
                  event.keyCode == 53 else { return event }
            self.breathing.stop()
            return nil
        }
    }

    // MARK: 菜单栏

    /// 菜单栏图标：只用小岛精灵，轮廓与程序坞图标一致
    /// （云朵身体 + 头顶小芽 + 闭眼弧线眼睛 + 小嘴；无 3 个小球、无呼吸环）
    /// template 单色剪影，深浅菜单栏自适应；眼睛/嘴巴镂空刻出
    private func makeIsletStatusImage() -> NSImage {
        // 20×18pt：身体宽约 17.6、高约 12.6，宽高比约 1.4:1，
        // 贴近程序坞图标里精灵的比例（顶部隆起、两侧小凸起、底部波浪）
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()
            // 身体剪影：主隆起 + 两侧小凸起 + 底部波浪凸起，叠成一朵云/小岛
            for rect in [
                NSRect(x: 1.6, y: 2.6, width: 16.8, height: 10.6), // 主体隆起
                NSRect(x: 3.4, y: 5.4, width: 13.2, height: 8.6),  // 顶部圆顶
                NSRect(x: 0.7, y: 4.6, width: 5.2, height: 5.6),   // 左侧小凸起
                NSRect(x: 14.1, y: 4.9, width: 5.2, height: 5.4),  // 右侧小凸起
                NSRect(x: 2.2, y: 1.5, width: 6.4, height: 4.6),   // 底部左波浪
                NSRect(x: 7.0, y: 1.1, width: 6.2, height: 4.4),   // 底部中波浪
                NSRect(x: 11.6, y: 1.5, width: 6.2, height: 4.6),  // 底部右波浪
            ] {
                NSBezierPath(ovalIn: rect).fill()
            }
            // 头顶小芽：弯茎
            let stem = NSBezierPath()
            stem.move(to: NSPoint(x: 10.0, y: 12.6))
            stem.curve(to: NSPoint(x: 10.0, y: 15.2),
                       controlPoint1: NSPoint(x: 9.8, y: 13.6),
                       controlPoint2: NSPoint(x: 10.2, y: 14.4))
            stem.lineWidth = 1.4
            stem.lineCapStyle = .round
            stem.stroke()
            // 两片叶子（旋转椭圆，左低右高与原图一致）
            for (cx, cy, angle) in [(7.5, 15.9, 36.0), (12.6, 16.1, -36.0)] {
                NSGraphicsContext.saveGraphicsState()
                let transform = NSAffineTransform()
                transform.translateX(by: CGFloat(cx), yBy: CGFloat(cy))
                transform.rotate(byDegrees: CGFloat(angle))
                transform.concat()
                NSBezierPath(ovalIn: NSRect(x: -2.9, y: -1.25,
                                            width: 5.8, height: 2.5)).fill()
                NSGraphicsContext.restoreGraphicsState()
            }
            // 闭眼弧线眼睛（带小睫毛）+ 小嘴：镂空刻出，清晰可辨
            if let context = NSGraphicsContext.current {
                context.compositingOperation = .destinationOut
            }
            for (cx, lashSide) in [(6.5, -1.0), (13.5, 1.0)] {
                let eye = NSBezierPath()
                eye.appendArc(withCenter: NSPoint(x: CGFloat(cx), y: 8.6),
                              radius: 1.75, startAngle: 202, endAngle: 338)
                eye.lineWidth = 1.4
                eye.lineCapStyle = .round
                eye.stroke()
                // 外侧小睫毛：弧线外端一根短斜线
                let lash = NSBezierPath()
                let outerX = CGFloat(cx) + CGFloat(lashSide) * 1.75
                lash.move(to: NSPoint(x: outerX, y: 7.95))
                lash.line(to: NSPoint(x: outerX + CGFloat(lashSide) * 0.85,
                                      y: 7.45))
                lash.lineWidth = 1.15
                lash.lineCapStyle = .round
                lash.stroke()
            }
            let mouth = NSBezierPath()
            mouth.appendArc(withCenter: NSPoint(x: 10.0, y: 6.7),
                            radius: 1.3, startAngle: 212, endAngle: 328)
            mouth.lineWidth = 1.25
            mouth.lineCapStyle = .round
            mouth.stroke()
            if let context = NSGraphicsContext.current {
                context.compositingOperation = .sourceOver
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "浮岛 Islet"
        return image
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = makeIsletStatusImage()
            button.toolTip = "浮岛 Islet"
            button.setAccessibilityLabel("浮岛 Islet")
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        DesktopTidy.shared.syncFromSystem()
        let lang = L10n.shared
        menu.removeAllItems()
        menu.addItem(withTitle: railPanel.isVisible && !isCollapsed
                     ? lang.t("隐藏竖栏", "Hide Rail")
                     : lang.t("显示竖栏", "Show Rail"),
                     action: #selector(toggleRail), keyEquivalent: "")
        let leftItem = NSMenuItem(title: lang.t("贴在左侧", "Stick to Left"),
                                  action: #selector(stickLeft), keyEquivalent: "")
        leftItem.state = store.side == .left ? .on : .off
        menu.addItem(leftItem)
        let rightItem = NSMenuItem(title: lang.t("贴在右侧", "Stick to Right"),
                                   action: #selector(stickRight), keyEquivalent: "")
        rightItem.state = store.side == .right ? .on : .off
        menu.addItem(rightItem)
        let autoHideItem = NSMenuItem(
            title: lang.t("自动隐藏（离开 4 秒收起）",
                          "Auto-Hide (collapses after 4s away)"),
            action: #selector(toggleAutoHide),
            keyEquivalent: "")
        autoHideItem.state = store.autoHide ? .on : .off
        menu.addItem(autoHideItem)
        // 语言 / Language 子菜单：跟随系统 / 中文 / English
        let languageItem = NSMenuItem(title: lang.t("语言", "Language"),
                                      action: nil, keyEquivalent: "")
        let languageMenu = NSMenu()
        let systemItem = NSMenuItem(
            title: lang.t("跟随系统", "Follow System"),
            action: #selector(setLanguageSystem), keyEquivalent: "")
        systemItem.state = lang.preference == .system ? .on : .off
        let zhItem = NSMenuItem(title: "中文",
                                action: #selector(setLanguageZh), keyEquivalent: "")
        zhItem.state = lang.preference == .zh ? .on : .off
        let enItem = NSMenuItem(title: "English",
                                action: #selector(setLanguageEn), keyEquivalent: "")
        enItem.state = lang.preference == .en ? .on : .off
        [systemItem, zhItem, enItem].forEach {
            $0.target = self
            languageMenu.addItem($0)
        }
        languageItem.submenu = languageMenu
        menu.addItem(languageItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: focus.barVisible
                     ? lang.t("收起专注条", "Collapse Focus Bar")
                     : lang.t("开始专注…", "Start Focus…"),
                     action: #selector(openFocus), keyEquivalent: "")
        menu.addItem(withTitle: lang.t("小憩 15 分钟", "Nap 15 min"),
                     action: #selector(startNap), keyEquivalent: "")
        menu.addItem(withTitle: lang.t("呼吸放松…", "Breathe…"),
                     action: #selector(openBreathing), keyEquivalent: "")
        menu.addItem(withTitle: lang.t("播客", "Podcasts"),
                     action: #selector(openPodcast), keyEquivalent: "")
        menu.addItem(withTitle: lang.t("写手记", "Write Journal"),
                     action: #selector(openJournal), keyEquivalent: "")
        let tidyItem = NSMenuItem(
            title: DesktopTidy.shared.desktopHidden
                ? lang.t("显示桌面文件", "Show Desktop Files")
                : lang.t("隐藏桌面文件", "Hide Desktop Files"),
            action: #selector(toggleDesktopFiles), keyEquivalent: "")
        tidyItem.state = DesktopTidy.shared.desktopHidden ? .on : .off
        menu.addItem(tidyItem)
        menu.addItem(withTitle: lang.t("一键归档桌面文件",
                                       "Archive Desktop Files"),
                     action: #selector(archiveDesktop), keyEquivalent: "")
        let undoItem = NSMenuItem(title: lang.t("撤销归档", "Undo Archive"),
                                  action: #selector(undoArchive),
                                  keyEquivalent: "")
        undoItem.isEnabled = DesktopArchiver.shared.canUndo
        menu.addItem(undoItem)
        menu.addItem(withTitle: CountdownModel.shared.hasCountdown
                     ? lang.t("编辑倒计时…", "Edit Countdown…")
                     : lang.t("添加倒计时…", "Add Countdown…"),
                     action: #selector(openCountdown), keyEquivalent: "")
        let sedentaryItem = NSMenuItem(
            title: lang.t("久坐提醒", "Sedentary Reminder"),
            action: #selector(toggleSedentaryReminder), keyEquivalent: "")
        sedentaryItem.state =
            HealthReminderModel.shared.sedentaryEnabled ? .on : .off
        menu.addItem(sedentaryItem)
        let bedtimeItem = NSMenuItem(
            title: lang.t("睡觉提醒（\(HealthReminderModel.shared.bedtimeText)）",
                          "Bedtime Reminder (\(HealthReminderModel.shared.bedtimeText))"),
            action: #selector(toggleBedtimeReminder), keyEquivalent: "")
        bedtimeItem.state =
            HealthReminderModel.shared.bedtimeEnabled ? .on : .off
        menu.addItem(bedtimeItem)
        menu.addItem(withTitle: lang.t("添加应用…", "Add App…"),
                     action: #selector(addApp), keyEquivalent: "")
        menu.addItem(.separator())
        let loginItem = NSMenuItem(title: lang.t("开机自启", "Launch at Login"),
                                   action: #selector(toggleLoginItem),
                                   keyEquivalent: "")
        loginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        menu.addItem(loginItem)
        menu.addItem(withTitle: lang.t("刷新天气（重新定位+联网）",
                                       "Refresh Weather (Relocate + Reconnect)"),
                     action: #selector(refreshWeather), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: lang.t("重启浮岛", "Restart Islet"),
                     action: #selector(restartIslet), keyEquivalent: "")
        menu.addItem(withTitle: lang.t("退出浮岛", "Quit Islet"),
                     action: #selector(quit), keyEquivalent: "q")
        menu.items.forEach { $0.target = self }
    }

    @objc private func setLanguageSystem() { L10n.shared.preference = .system }
    @objc private func setLanguageZh() { L10n.shared.preference = .zh }
    @objc private func setLanguageEn() { L10n.shared.preference = .en }

    @objc private func toggleRail() {
        if railPanel.isVisible && !isCollapsed {
            store.popover = nil
            cancelHide()
            railPanel.orderOut(nil)
        } else {
            isCollapsed = false
            store.setRailCollapsed(false)
            positionRailPanel(animated: false)
            railPanel.orderFrontRegardless()
            if store.autoHide && !mouseIsInside() {
                scheduleHide(after: 6)
            }
        }
    }

    @objc private func toggleAutoHide() {
        store.autoHide.toggle()
    }

    @objc private func stickLeft() {
        store.side = .left
        expandRail()
    }

    @objc private func stickRight() {
        store.side = .right
        expandRail()
    }

    private func openPopover(_ kind: PopoverKind) {
        expandRail()
        store.popover = kind
    }

    @objc private func openFocus() { focus.toggleBar() }
    @objc private func openBreathing() { openPopover(.breathing) }
    @objc private func openPodcast() { openPopover(.podcast) }
    @objc private func openJournal() { SystemJournal.open() }
    @objc private func toggleDesktopFiles() { DesktopTidy.shared.toggle() }
    @objc private func archiveDesktop() {
        DesktopArchiver.shared.archiveDesktop()
    }
    @objc private func undoArchive() { DesktopArchiver.shared.undoArchive() }

    @objc private func startNap() {
        focus.startNap()
    }

    @objc private func openCountdown() {
        CountdownModel.shared.syncDraft()
        SettingsNavModel.shared.category = .countdown
        focus.settingsVisible = true
    }

    @objc private func toggleSedentaryReminder() {
        HealthReminderModel.shared.sedentaryEnabled.toggle()
    }

    @objc private func toggleBedtimeReminder() {
        HealthReminderModel.shared.bedtimeEnabled.toggle()
    }

    @objc private func addApp() {
        expandRail()
        store.addViaPanel()
    }

    @objc private func toggleLoginItem(_ sender: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
                sender.state = .off
            } else {
                try SMAppService.mainApp.register()
                sender.state = .on
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = L10n.shared.t("开机自启设置失败",
                                              "Couldn't set Launch at Login")
            alert.informativeText = L10n.shared.t(
                "请把「浮岛」移到「应用程序」文件夹后再试。",
                "Move Islet to the Applications folder and try again.")
            alert.runModal()
        }
    }

    @objc private func refreshWeather() {
        WeatherStore.shared.refreshNow()
    }

    @objc private func restartIslet() {
        AppRestart.restart()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

@main
struct DeskIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}
