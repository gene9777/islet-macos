<p align="center">
  <img src="icon.png" width="128" height="128" alt="浮岛 Islet 小岛精灵图标">
</p>

<h1 align="center">浮岛 Islet</h1>

<p align="center">
  贴在屏幕边缘的一座小岛：常用应用、专注、呼吸、桌面整理，都在手边。<br>
  A tiny island on your screen edge: favorite apps, focus, breathing, and desktop tidying — always within reach.
</p>

<p align="center">
  macOS 13+ · SwiftUI + AppKit · 中文 / English · MIT
</p>

<!-- 截图占位：发布前把截图放进 docs/screenshots/ 并取消注释
<p align="center">
  <img src="docs/screenshots/rail.png" width="720" alt="浮岛侧边栏">
</p>
-->

## 简介 / About

程序坞里的应用越来越多，找常用软件反而眼花缭乱。浮岛把最常用的 14 个应用收进一条贴边的透明玻璃侧栏：鼠标贴到屏幕边缘就唤出，离开自动收起，不占桌面、不挡窗口。

侧栏顶部是城市天气，下面是应用双列，底部是专注、呼吸、播客、手记、整理、设置。专注顶栏、久坐与睡觉提醒、全屏呼吸、桌面一键归档，都在同一个小应用里。

The Dock keeps growing until finding your everyday apps becomes a chore. Islet tucks your 14 most-used apps into a translucent glass rail hugging the screen edge: move the mouse to the edge to summon it, move away and it tucks itself back. Weather on top, apps in two columns, and focus / breathing / podcasts / journal / tidy / settings at the bottom — plus a focus bar, sedentary & bedtime reminders, fullscreen breathing, and one-click desktop archiving.

## 功能 / Features

- **贴边侧栏**：透明玻璃、双列 14 个应用位、自动隐藏、极边缘唤起、贴左/贴右、透明度可调
  Edge-hugging glass rail, 14 app slots in two columns, auto-hide, edge wake, left/right side, adjustable opacity
- **智能前两位**：按使用习惯自动排最常用应用，其余自己添加（拖放 / 右键），悬停显示名称
  First two slots auto-filled by usage; add the rest by drag-and-drop or right-click; hover shows names
- **天气**：城市 + 温度 + 状况，多数据源轮换、缓存先行、右键刷新（重新定位+联网），点击打开系统天气
  City weather with multi-source fallback, cache-first display, right-click refresh, click to open Apple Weather
- **专注**：顶部专注条（大字任务 + 表盘时长 5–90 分钟 + 自定义 + 小憩）、预设事项、专注统计（今日/本周/7 天柱状图）
  Focus bar with big task text, dial durations, presets, and statistics
- **健康提醒**：久坐提醒（默认 30 分钟）与 23:00 睡觉提醒，默认开启、不开专注也会提醒
  Sedentary (30 min) and 23:00 bedtime reminders, on by default, independent of focus
- **呼吸**：全屏沉浸呼吸（放松 4-4-6 / 专注 4-4-4-4 / 助眠 4-7-8）+ 白噪音 / 雨声 / 轻音乐（程序合成，无音频文件）
  Fullscreen breathing with procedurally generated white noise, rain, and ambient music
- **桌面整理**：一键隐藏/显示桌面文件；一键归档散文件到「浮岛整理」按类型分文件夹，可撤销
  Hide/show desktop icons; archive loose files by type with undo
- **倒计时**：侧栏底部可选按天倒计时（项目 + 日期），不添加就不显示
  Optional days-countdown at the rail bottom
- **播客 / 手记**：热门播客推荐；手记直接打开苹果系统 Journal
  Podcast picks; journal opens Apple Journal
- **中英双语**：跟随系统语言，可手动切换
  Chinese / English UI following the system language
- **菜单栏**：小岛精灵轮廓图标，含刷新天气、重启浮岛、开机自启等
  Menu-bar sprite icon with weather refresh, restart, launch-at-login, and more

## 截图 / Screenshots

> 发布前补充：侧边栏全貌、专注顶栏、全屏呼吸、桌面整理前后对比、设置页。
> TODO before release: rail overview, focus bar, fullscreen breathing, tidy before/after, settings.

<!-- ![侧边栏](docs/screenshots/rail.png) -->
<!-- ![专注顶栏](docs/screenshots/focus.png) -->
<!-- ![全屏呼吸](docs/screenshots/breathing.png) -->

## 安装 / Install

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
git clone https://github.com/<你的用户名>/islet-macos.git
cd islet-macos
bash build.sh
open "浮岛 Islet.app"
```

单文件 Swift 工程，`build.sh` 用 `swiftc -O -parse-as-library` 编译并打包成 app（arm64 / Intel 按本机架构）。

Requires Xcode Command Line Tools. Single-file Swift project; `build.sh` compiles with `swiftc -O -parse-as-library` and bundles the app for your Mac's architecture.

## 权限说明 / Permissions

| 权限 | 用途 | 不允许会怎样 |
|---|---|---|
| 定位 Location | 显示所在城市天气 | 自动用网络定位兜底，天气照常显示 |
| 通知 Notifications | 专注到点、久坐、睡觉提醒 | 提醒改走全屏/浮窗，不弹系统通知 |
| 桌面文件夹 Desktop | 一键归档桌面散文件（首次归档时询问） | 归档功能不可用，其他功能不受影响 |

## 隐私 / Privacy

浮岛**不收集、不上传任何个人数据**，没有账号、没有统计、没有广告。所有设置、专注记录、倒计时都只存在本机。
联网请求只有：天气（Open-Meteo / wttr.in / met.no）、IP 定位兜底（ipwho.is / ipapi.co）、播客榜单（Apple iTunes RSS）。定位坐标只用于查询当地天气。

Islet collects **no personal data** — no accounts, no analytics, no ads. Settings, focus records, and countdowns stay on your Mac. Network requests are limited to weather, IP-location fallback, and the podcast chart listed above.

## 路线图 / Roadmap

- [ ] 签名公证，免右键打开（Sign & notarize)
- [ ] 疲劳值与自动休息提醒（Fatigue meter & auto break reminders)
- [ ] 更多侧栏小组件（More rail widgets)
- [ ] Mac App Store 版评估（Evaluate a Mac App Store edition)

## 许可 / License

[MIT](LICENSE) © Gene
