<div align="center">
  <img src="assets/icon.png" alt="OrbitRing Logo" width="88" height="88" />
  <h1>OrbitRing</h1>
  <p><strong>轻量级 macOS 原生径向环形启动器</strong></p>
  <p>菜单栏常驻 · 屏幕居中大圆盘 · 支持双击 ⌘ 唤起 · 3–8 槽位自由定制 · 100% 本地离线</p>
  <p>
    <a href="https://github.com/RyanYi8/orbit-ring/releases"><img src="https://img.shields.io/github/v/release/RyanYi8/orbit-ring?label=Release&color=007AFF" alt="Release" /></a>
    <a href="https://github.com/RyanYi8/orbit-ring/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/RyanYi8/orbit-ring/ci.yml?branch=main&label=CI" alt="CI" /></a>
    <img src="https://img.shields.io/badge/macOS-15.0%2B-black?logo=apple" alt="macOS 15.0+" />
    <img src="https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white" alt="Swift 6.2" />
    <img src="https://img.shields.io/badge/Dependencies-Zero-28CD41" alt="Zero Dependencies" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" /></a>
  </p>
  <p><strong>简体中文</strong> | <a href="README_en.md">English</a></p>
</div>

<p align="center">
  <img src="assets/demo.gif" alt="OrbitRing 动态交互演示" width="760" />
</p>

---

## 核心特性

- **菜单栏常驻，零打扰**：默认隐藏 Dock 图标，无焦点悬浮展示，空闲零后台轮询、极低内存与 CPU 占用。
- **灵活的全局唤起**：支持常规组合键（如 `⌥ Space`、`⌘ O`）与**双击修饰键**（如 `双击 ⌘`、`双击 ⌥`、`双击 ⌃`、`双击 ⇧`），内置防 `⌘C / ⌘V` 与长按误触保护。
- **屏幕居中大圆盘与清晰反馈**：圆盘默认弹出在当前屏幕正中央，大图标与名称标签一目了然；点击确认时零延迟异步启动目标，并附带脉冲高亮、图标弹跳、涟漪扩散与触控板轻触觉反馈。
- **3–8 个槽位无损切换**：可随时在 `3` 到 `8` 个槽位间切换，调小数量仅隐藏尾部槽位不丢失配置，调大后自动无损恢复。
- **4 类常用动作**：支持启动/前置切换**应用程序**、打开**文件夹**、打开**文件**与打开**网页 URL**；支持失效路径标注与一键修复。
- **防误触与配置备份**：支持全屏应用自动暂停、排除应用名单、登录自启、菜单栏一键暂停/恢复以及本地 JSON 导入/导出备份。

---

## 下载、安装与首次授权

> **系统要求**：**macOS 15.0（Sequoia）及以上** · **Universal 通用包**（同时内置 Apple Silicon `arm64` 与 Intel `x86_64` 原生代码，M 系列与 Intel Mac 下载同一个安装包即可，无需区分架构）。

### 1. 下载与安装
1. 前往 [**GitHub Releases**](https://github.com/RyanYi8/orbit-ring/releases) 下载最新 Universal 通用版安装包 `OrbitRing-*-universal.dmg`（同时原生支持 Apple Silicon 与 Intel Mac）。
2. 双击打开 `.dmg`，将 **`OrbitRing.app`** 拖入 **`Applications`**（应用程序）文件夹。
3. 从「应用程序」或 Spotlight 启动 **OrbitRing**，顶部菜单栏会出现圆形常驻图标。

> **首次打开未公证开源版提示说明**：开源发行版未使用付费 Apple Developer ID 公证，首次打开若遇到 macOS 提示“无法验证开发者”，请前往 **系统设置 → 隐私与安全性** 点击 **「仍要打开」**（或在终端执行 `xattr -dr com.apple.quarantine /Applications/OrbitRing.app`），也可直接克隆仓库用 Xcode + 免费 Apple ID 本地签名运行。

### 2. 授予「辅助功能」权限
OrbitRing 需要 macOS「辅助功能」权限以监听全局快捷键、拦截圆盘鼠标点击并恢复已运行的应用窗口。

<p align="center">
  <img src="assets/permission-guide.png" alt="OrbitRing 辅助功能权限引导弹窗" width="460" />
</p>

1. 首次启动未授权时会自动弹出引导窗口，点击 **「前往系统设置授权」**。
2. 在打开的 **系统设置 → 隐私与安全性 → 辅助功能** 中，勾选 **OrbitRing**。
3. **无需手动刷新**：弹窗会自动检测授权状态，勾选后立即切换为「授权已生效！」并自动激活全局快捷键。

> 若后续更新覆盖安装导致旧权限条目失效，启动时同样会自动弹窗提醒；在系统辅助功能列表中取消并重新勾选（或删除旧项后重新添加）即可自动恢复。

---

## 使用指南

### 1. 呼出圆盘与日常操作

<p align="center">
  <img src="assets/hero-ring.png" alt="OrbitRing 悬浮圆盘界面" width="760" />
</p>

- **唤起**：在任意非排除应用中按下全局快捷键（如 `双击 ⌘`），圆盘立即在当前光标所在屏幕正中央弹出。
- **启动项目**：将鼠标移至目标扇区（对应扇区与外弧实时高亮，中心显示目标名称与类型），直接**左键点击**即可立即触发确认动效并启动/切换目标。
- **快速进入设置**：鼠标移至圆盘中间（显示「偏好设置 / 点击打开」）直接左键点击，即可快速打开偏好设置窗口。
- **关闭圆盘**：
  - 点击**圆盘外部任意空白区域**立即关闭（点击事件不会透传到底层窗口）；
  - 按 `Esc` 键或再次按下全局快捷键关闭；
  - 误点圆盘内部的空槽位时，圆盘保持打开不消失、不透传到底层。

### 2. 配置圆环与槽位个数
点击顶部菜单栏 OrbitRing 图标 → **「偏好设置…」**（或 `⌥⌘,`），进入 **「圆环配置」** 页面：

<p align="center">
  <img src="assets/settings-ring.png" alt="OrbitRing 圆环配置界面" width="820" />
</p>

- **调整圆盘个数**：在顶部 **「圆盘个数」** 分段条选择 `3 个` – `8 个`，圆盘按 `360° / N` 均匀排布（1 号槽位始终固定在正上方 12 点钟方向）。缩小个数时尾部已配置槽位会被安全隐藏，增加个数即可无损恢复。
- **添加或更换目标**：选中任意槽位后，点击右侧 **「＋ 添加目标 / 更换目标」** 选择应用、文件夹、文件或输入网址；也可以**直接从 Finder 把应用、文件夹或文件拖进目标槽位**。
- **调整顺序与改名**：在左侧环形配置盘中**拖动任意两个槽位即可交换位置**；右侧可自定义显示名称或清空槽位，所有改动自动保存并实时生效。

### 3. 设置全局快捷键与触发模式
切换到 **「触发与通用」** 页面：

<p align="center">
  <img src="assets/settings-trigger.png" alt="OrbitRing 触发与通用设置界面" width="780" />
</p>

- **录制全局快捷键**：点击快捷键按钮进入录制状态，按 `Esc` 取消：
  - **双击修饰键**：快速连按两下 `⌘`、`⌥`、`⌃` 或 `⇧`（例如录制成 **`双击 ⌘`**）；
  - **传统组合键**：按下任意「修饰键 + 主键」（如 `⌥ Space`、`⌘ O`），自动检测系统热键冲突。
- **两种触发模式**：
  - **弹出后常驻，点击项目或外部关闭（默认）**：唤起后松开快捷键圆盘保持显示，直到点击有效项触发或点击外部区域关闭。
  - **按住热键，滑动后松开触发**：按住快捷键弹出圆环，滑动光标指向目标扇区后松开快捷键即刻触发（支持无限径向甩动）。
- **登录自启**：勾选「登录 macOS 时自动启动」，开机后自动常驻菜单栏。

### 4. 防误触与配置备份
- **防误触**：在「防误触」页可开启「全屏应用时暂停唤起」，或添加「排除应用」（如游戏、远程桌面），当这些应用位于前台时快捷键原样透传。
- **菜单栏快捷控制**：点击顶部菜单栏图标可随时查看运行状态、一键「暂停/恢复唤起」、打开偏好设置或退出应用。
- **导入与导出**：在「备份与权限」页可将全部槽位与偏好设置导出为 JSON 文件，或从 JSON 文件校验并导入恢复。

---

## 路线图（Roadmap）

欢迎在 [Issues](https://github.com/RyanYi8/orbit-ring/issues) 或 [Discussions](https://github.com/RyanYi8/orbit-ring/discussions) 中告诉我们你最期待的功能！

- [ ] **弹出位置选项**：支持切换「屏幕正中央」与「跟随鼠标光标位置」
- [ ] **多圆环与二级子环**：支持为不同场景配置多个独立圆环或嵌套子环
- [ ] **前台应用感知自动切换**：根据当前激活 App 自动切换专属圆环（Context-Aware Rings）
- [ ] **更多动作类型**：支持 Shell / AppleScript、快捷指令（Shortcuts）与常用系统动作
- [ ] **键盘辅助与外观自定义**：支持数字键 `1–8` 快选、自定义圆盘尺寸与主题配色

---

## 本地构建与开发

### 环境要求
- **系统**：macOS 15.0（Sequoia）及以上
- **开发工具**：Xcode 26.2 / 26.3+（或 Swift 6.2+ Command Line Tools）
- **依赖**：零外部第三方依赖，仅使用 macOS 原生系统框架

### 使用 Xcode 运行与测试
1. 打开 `OrbitRing.xcodeproj`。
2. 在 `OrbitRing` Target 的 **Signing & Capabilities** 中勾选 `Automatically manage signing` 并选择你的 Apple ID（免费 Personal Team 即可，固定证书签名可避免重编译后反复重新授权）。
3. 按 **`⌘R`** 直接编译运行 `OrbitRing.app`，按 **`⌘U`** 运行全部单元测试。

### 命令行测试与打包
```bash
# 运行全部 Swift Testing 单元测试
./scripts/test.sh

# 构建 Release .app 与拖拽安装包 .dmg（输出至 .build/dist/）
./scripts/package-app.sh
```

---

## 隐私、反馈与开源协议

- **100% 本地离线**：无账号系统、无网络请求、无遥测或日志上报；配置原子保存于 `~/Library/Application Support/OrbitRing/config.json`。
- **反馈与贡献**：遇到问题请提交 [**Bug Report**](https://github.com/RyanYi8/orbit-ring/issues/new?template=bug_report.yml)，有好点子欢迎提 [**Feature Request**](https://github.com/RyanYi8/orbit-ring/issues/new?template=feature_request.yml) 或发起 Pull Request！
- **开源协议**：基于 [MIT License](LICENSE) 开源。如果 OrbitRing 帮到了你，欢迎点一颗 ⭐ **Star** 支持！
