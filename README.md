<p align="center">
  <img src="icon.png" width="120" height="120" alt="浮岛 Islet 小岛精灵图标">
</p>

<h1 align="center">浮岛 Islet</h1>

<p align="center">
  <b>贴在屏幕边缘的一座小岛</b> —— 常用应用、专注、呼吸、桌面整理，都在手边。<br>
  <i>A tiny island on your screen edge — favorite apps, focus, breathing, and desktop tidying, always within reach.</i>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13%2B-black?logo=apple" alt="macOS 13+">
  <img src="https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-orange?logo=swift" alt="Swift">
  <img src="https://img.shields.io/badge/UI-%E4%B8%AD%E6%96%87%20%2F%20English-blue" alt="中文 / English">
  <img src="https://img.shields.io/badge/License-MIT-green" alt="MIT License">
</p>

<p align="center">
  <img src="docs/screenshots/%E6%88%AA%E5%B1%8F2026-12-13%2012.34.13.png" width="720" alt="浮岛 Islet 侧边栏全貌">
</p>

> 程序坞里的应用越来越多，找常用软件反而眼花缭乱。浮岛把最常用的 14 个应用收进一条贴边的透明玻璃侧栏：鼠标贴到屏幕边缘就唤出，离开自动收起，不占桌面、不挡窗口。侧栏顶部是城市天气，下面是应用双列，底部是专注、呼吸、播客、手记、整理、设置。
>
> The Dock keeps growing until finding your everyday apps becomes a chore. Islet tucks your 14 most-used apps into a translucent glass rail hugging the screen edge: move the mouse to the edge to summon it, move away and it tucks itself back.

## ✨ 亮点功能 / Highlights

| | 功能 | 一句话 |
|---|---|---|
| 🏝️ | **侧边启动器** | 透明玻璃侧栏、双列 **14 个应用位**、自动隐藏、极边缘唤起、贴左/贴右、透明度可调；前两位按使用习惯智能排序，悬停显示名称 |
| 🌤️ | **天气** | 城市 + 温度 + 状况，多数据源轮换、缓存先行；**右键刷新**（重新定位 + 联网），点击打开系统天气 |
| 🎯 | **专注顶栏** | 大字任务 + 表盘时长（5–90 分钟 / 自定义 / 小憩），**预设事项**一键开始，**专注统计**（今日 / 本周 / 7 天柱状图 / 事项 Top 3） |
| 🌬️ | **全屏呼吸** | 沉浸全屏呼吸圆（放松 4-4-6 / 专注 4-4-4-4 / 助眠 4-7-8）+ 白噪音 / 雨声 / 轻音乐，全部程序合成、无音频文件 |
| 🧹 | **桌面整理** | 一键隐藏/显示桌面文件；一键归档散文件到「浮岛整理」按类型分文件夹，**可撤销** |
| 🪑 | **健康提醒** | 久坐提醒（默认 30 分钟）与 **23:00 睡觉提醒**，默认开启、不开专注也会提醒 |
| 📅 | **倒计时** | 侧栏底部可选按天倒计时（项目 + 日期），不添加就不显示 |
| 🌏 | **中英双语** | 跟随系统语言，可手动切换中文 / English |

## 📸 界面一览 / Screenshots

<!-- 截图占位：把截图放进 docs/screenshots/ 后，下面的图片会自动显示
     rail.png      侧边栏全貌（顶部天气 + 14 应用双列 + 功能区）
     focus.png     专注顶栏运行态（大字任务 + 倒计时）
     breathing.png 全屏呼吸（呼吸圆 + 阶段文字）
     settings.png  设置页（专注面板 / 侧边面板分组）
-->

| 侧边栏 Rail | 专注顶栏 Focus bar |
|---|---|
| ![侧边栏](docs/screenshots/%E6%88%AA%E5%B1%8F2026-12-13%2012.34.13.png) | ![专注顶栏](docs/screenshots/%E6%88%AA%E5%B1%8F2026-12-13%2012.36.12.png) |

| 设置 Settings | 专注完成 Focus done |
|---|---|
| ![设置](docs/screenshots/%E6%88%AA%E5%B1%8F2026-12-13%2012.37.11.png) | ![专注完成](docs/screenshots/%E6%88%AA%E5%B1%8F2026-12-13%2012.40.10.png) |

## 🔍 功能详解 / In detail

### 🏝️ 侧边启动器

- 贴边透明玻璃竖栏，位于桌面层之上、普通窗口之下，不抢焦点
- 双列 14 个应用位，两条发丝线之间垂直均匀分布；没排满时自动均布，不留空白
- 前两位为智能位：按本应用启动计数 + 系统使用记录自动排最常用应用，可右键固定
- 其余位置自己添加：拖放应用图标、右键「添加应用…」、菜单栏添加；右键移除
- 鼠标贴到屏幕极边缘停留唤起；离开 4 秒自动收成贴边细条；点栏外立即收回
- 贴左 / 贴右可切换，侧栏透明度可调（设置 → 侧边面板 → 侧边外观）

### 🌤️ 天气

- 顶部显示城市、温度、天气状况，悬停看未来时段温度
- 多数据源轮换（Open-Meteo → wttr.in → met.no），任一成功即显示；缓存先行，启动不空白
- **右键天气区 →「刷新天气（重新定位 + 联网）」**，或菜单栏「刷新天气」
- 左键点击打开苹果系统天气；无数据时点击立即重试

### 🎯 专注

- 顶部专注条：大字输入「今天最要紧的一件事」，表盘按钮选时长（5/10/15/30/60/90 分钟）、自定义分钟、小憩 15 分钟
- 运行态：任务大字 + 倒计时 + 暂停 / 取消 / 完成，完成计数徽章
- **预设事项**：常用专注（事项 + 时长）存成预设，顶栏菜单一键开始，设置里可编辑
- **专注统计**：今日完成与分钟、本周分钟、累计次数、最近 7 天柱状图、按事项 Top 3
- 到点提醒四种方式：全屏（四种氛围背景）/ 浮窗 / 系统通知 / 仅图标
- 专注条位于桌面最底层，不挡正在用的窗口

### 🌬️ 呼吸

- 点「开始呼吸」进入**全屏沉浸**：大呼吸圆随节奏缩放，圆内阶段文字 + 倒计时，Esc 退出
- 三种节奏：放松 4-4-6、专注 4-4-4-4、助眠 4-7-8
- 声音可选：白噪音（粉红噪声）/ 雨声 / 轻音乐（和弦垫音 + 慢琶音），全部程序实时合成，淡入淡出、音量可调

### 🧹 桌面整理

- 点「整理」一键隐藏桌面文件，再点恢复（状态与系统同步）
- 右键「整理」→ 一键归档：桌面散文件按截图 / 图片 / 文档 / 安装包 / 音视频 / 其他移入「浮岛整理」子文件夹，重名不覆盖
- **撤销归档**：按清单把文件移回原位

### 🪑 健康提醒

- **久坐提醒**：连续使用达阈值（默认 30 分钟）提醒起身活动，离开自动清零，默认开启、独立于专注
- **睡觉提醒**：每晚 23:00 提醒休息（可改时间），浮窗带「呼吸放松一下」入口，默认开启
- 菜单栏可快速开关两项提醒

### 📅 倒计时 · 🎙️ 播客 · 📓 手记

- 倒计时：侧栏底部显示「128 天 + 项目名」，当天高亮、过期显示已过天数；设置或菜单栏添加
- 播客：热门播客推荐，点开在播客 App 播放
- 手记：直接打开苹果系统 Journal

### ⚙️ 设置与菜单栏

- 设置分两大组：**专注面板**（概览统计 / 专注预设 / 健康提醒 / 外观与提醒）与 **侧边面板**（侧边外观 / 倒计时），苹果式左上角关闭钮
- 菜单栏小岛精灵轮廓图标：显示竖栏、刷新天气、重启浮岛、开机自启、语言、贴边侧、提醒开关

## 📦 安装 / Install

### 下载 Release（推荐）/ Download a release

1. 在 GitHub Releases 下载 `浮岛 Islet.app.zip` 并解压
2. 把「浮岛 Islet.app」拖进「应用程序」文件夹
3. **首次打开请右键点应用 →「打开」→ 再点「打开」**。本应用未做苹果签名公证，直接双击会被系统拦截，这是正常现象
4. 如果仍提示「已损坏」或无法打开，在终端执行后重试：

   ```bash
   xattr -dr com.apple.quarantine "/Applications/浮岛 Islet.app"
   ```

5. 启动后鼠标贴到屏幕右边缘即可唤出侧栏；菜单栏小岛精灵图标里可开启「开机自启」

1. Download `浮岛 Islet.app.zip` from GitHub Releases and unzip
2. Drag **浮岛 Islet.app** into Applications
3. **First launch: right-click the app → Open → Open again.** The app is not notarized, so a plain double-click is blocked by Gatekeeper
4. If macOS still refuses, run the `xattr` command above in Terminal and retry
5. Move the mouse to the right screen edge to summon the rail; enable launch-at-login from the menu-bar icon

### 从源码构建 / Build from source

需要 Xcode 命令行工具（`xcode-select --install`）：

```bash
git clone https://github.com/gene9777/islet-macos.git
cd islet-macos
bash build.sh
open "浮岛 Islet.app"
```

单文件 Swift 工程，`build.sh` 用 `swiftc -O -parse-as-library` 编译并打包成 app（arm64 / Intel 按本机架构）。

Requires Xcode Command Line Tools. Single-file Swift project; `build.sh` compiles with `swiftc -O -parse-as-library` and bundles the app for your Mac's architecture.

## 🔐 权限说明 / Permissions

| 权限 | 用途 | 不允许会怎样 |
|---|---|---|
| 定位 Location | 显示所在城市天气 | 自动用网络定位兜底，天气照常显示 |
| 通知 Notifications | 专注到点、久坐、睡觉提醒 | 提醒改走全屏/浮窗，不弹系统通知 |
| 桌面文件夹 Desktop | 一键归档桌面散文件（首次归档时询问） | 归档功能不可用，其他功能不受影响 |

## 🛡️ 隐私 / Privacy

浮岛**不收集、不上传任何个人数据**，没有账号、没有统计、没有广告。所有设置、专注记录、倒计时都只存在本机。
联网请求只有：天气（Open-Meteo / wttr.in / met.no）、IP 定位兜底（ipwho.is / ipapi.co）、播客榜单（Apple iTunes RSS）。定位坐标只用于查询当地天气。

Islet collects **no personal data** — no accounts, no analytics, no ads. Settings, focus records, and countdowns stay on your Mac. Network requests are limited to weather, IP-location fallback, and the podcast chart listed above.

## 🗺️ 路线图 / Roadmap

- [ ] 签名公证，免右键打开（Sign & notarize)
- [ ] 疲劳值与自动休息提醒（Fatigue meter & auto break reminders)
- [ ] 更多侧栏小组件（More rail widgets)
- [ ] Mac App Store 版评估（Evaluate a Mac App Store edition)

## 📄 许可 / License

[MIT](LICENSE) © Gene
