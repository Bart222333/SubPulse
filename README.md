# SubPulse

**简体中文** | [English](README_EN.md)

轻量、原生、多端互通的机场订阅流量监控工具，支持 **macOS**、**Android** 与 **iOS** 三端。

通过解析标准订阅链接返回的 `Subscription-Userinfo` 响应头，实时展示剩余流量、已用比例与到期时间；数据仅存储在本地设备，不经过任何第三方服务器。

---

## 核心特性

- **原生三端体验**
  - **macOS**：常驻菜单栏（`MenuBarExtra`），直接显示主机场剩余流量，点开弹窗自动刷新（带 30 秒防抖冷却）。
  - **Android**：Jetpack Compose 原生应用，支持 **5 种低饱和度主题色**、**暗透白字 / 浅色黑字桌面小组件**（可调背景不透明度 + 一键原地刷新按钮）。
  - **iOS**：SwiftUI 原生应用，兼容 **iOS 15.0+**，内置 **WidgetKit 桌面小组件**（iOS 17+ 支持桌面原地刷新，iOS 15/16 点击快速拉起刷新）。
- **主机场聚焦**
  - 支持多订阅管理，点击星标即可一键切换「主机场」，顶部汇总与桌面小组件/菜单栏自动同步。
- **跨端剪贴板同步**
  - macOS / Android / iOS 三端共用同一套 JSON 配置格式，支持一键「导出到剪贴板」与「从剪贴板导入」，同步名称、订阅链接、`User-Agent` 与 API Key。
- **API 用量模块（v1.6）**
  - 在设置中填入 **Wokey** 与 **DeepSeek 官方** API Key 后，主界面新增 API 卡片：Wokey 显示余额（USD）、累计已用、请求数、输入/输出 Token 与今日花费；DeepSeek 显示余额（CNY）与账户可用状态。
  - 每日花费由本地余额快照差值推算（保留 30 天，点开卡片看近 7 天柱状图；充值当天花费会低估），余额低于 5（各自币种）时卡片警示「余额偏低」。
  - API Key 随 WebDAV 同步与剪贴板导出/导入到其他设备（与订阅链接同级），旧版本配置向后兼容。
- **应用内检查更新**
  - 通过 GitHub Releases 重定向检查最新版本（不消耗 GitHub API 额度），Android 支持应用内进度条下载并直接唤起安装，iOS 支持一键拉起 **TrollStore** 安装。

---

## 下载与安装

前往 [Releases](https://github.com/Bart222333/SubPulse/releases/latest) 页面下载对应平台的最新安装包：

| 平台 | 文件名 | 安装说明 |
| :--- | :--- | :--- |
| **Android** | `SubPulse.apk` | 直接安装；在桌面长按添加「SubPulse 流量卡片」小组件 |
| **iOS** | `SubPulse.ipa` | 无签名包，使用 **TrollStore** 或 **AltStore** 侧载安装（兼容 iOS 15+） |
| **macOS** | `SubPulse-macOS.zip` | 解压后将 `SubPulse.app` 拖入应用程序目录运行 |

---

## 目录结构

```text
SubPulse/
├── macos/                  # macOS SwiftUI 菜单栏应用（SwiftPM）
├── android/                # Android Kotlin + Jetpack Compose 应用与桌面小组件
├── ios/                    # iOS SwiftUI 应用与 WidgetKit 小组件（XcodeGen）
└── .github/workflows/      # GitHub Actions 自动构建与三端 Release 发布工作流
```

---

## 本地构建与自动发布

### macOS
```bash
bash macos/build_app.sh
```

### Android
```bash
cd android && ./gradlew assembleDebug
```

### iOS & 三端自动发版
本项目已配置 GitHub Actions 工作流（`.github/workflows/release.yml`）。推送新的版本标签后，云端会自动编译 Android APK、iOS IPA 与 macOS ZIP 并创建 Release：

```bash
git tag v1.3.0
git push origin v1.3.0
```
