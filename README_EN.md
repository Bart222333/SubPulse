# SubPulse

[简体中文](README.md) | **English**

A lightweight, native, cross-platform proxy subscription traffic monitor for **macOS**, **Android**, and **iOS**.

SubPulse parses the standard `Subscription-Userinfo` HTTP response header to display remaining data, usage percentage, and expiration dates in real time. All subscription data is stored locally on your devices with no third-party servers involved.

---

## Features

- **Native Multi-Platform Experience**
  - **macOS**: Lives in the menu bar (`MenuBarExtra`), displays primary subscription remaining traffic directly, and auto-refreshes when opened (with a 30-second cooldown).
  - **Android**: Native Jetpack Compose app with **5 low-saturation theme presets** and a **translucent dark / light home screen widget** (adjustable background opacity + one-tap background refresh).
  - **iOS**: Native SwiftUI app compatible with **iOS 15.0+**, including **WidgetKit home screen widgets** (in-place interactive refresh on iOS 17+, quick URL refresh on iOS 15/16).
- **Primary Subscription Focus**
  - Manage multiple subscriptions and star any item to set it as your primary subscription, automatically synced to the header summary, menu bar, and home screen widgets.
- **Cross-Platform Clipboard Sync**
  - Unified JSON format across macOS, Android, and iOS. One-tap export/import via clipboard (syncs name, subscription URL, `User-Agent`, and API keys).
- **API Usage Module (v1.6)**
  - Enter your **Wokey** and **DeepSeek (official)** API keys in Settings to get API cards on the home screen: Wokey shows balance (USD), total spent, request count, input/output tokens, and today's spend; DeepSeek shows balance (CNY) and account availability.
  - Daily spend is derived from local balance snapshots (30-day history, tap a card for the 7-day bar chart; top-up days underestimate spend). Cards warn "low balance" below 5 in each currency.
  - API keys sync across devices via WebDAV and clipboard export/import (same sensitivity level as subscription URLs); older config formats remain compatible.
- **In-App Update Checker**
  - Checks the latest version via GitHub Releases redirect (avoids GitHub API rate limits). Android supports in-app APK download with progress and direct install; iOS supports one-tap **TrollStore** installation.

---

## Download & Installation

Download the latest builds from [Releases](https://github.com/Bart222333/SubPulse/releases/latest):

| Platform | File | Notes |
| :--- | :--- | :--- |
| **Android** | `SubPulse.apk` | Install directly; long-press the home screen to add the **SubPulse** widget |
| **iOS** | `SubPulse.ipa` | Unsigned IPA; sideload via **TrollStore** or **AltStore** (iOS 15+) |
| **macOS** | `SubPulse-macOS.zip` | Unzip and drag `SubPulse.app` into `/Applications` |

---

## Project Structure

```text
SubPulse/
├── macos/                  # macOS SwiftUI menu bar app (SwiftPM)
├── android/                # Android Kotlin + Jetpack Compose app & AppWidget
├── ios/                    # iOS SwiftUI app & WidgetKit extension (XcodeGen)
└── .github/workflows/      # GitHub Actions CI & automated multi-platform Releases
```

---

## Build & Release

### macOS
```bash
bash macos/build_app.sh
```

### Android
```bash
cd android && ./gradlew assembleDebug
```

### iOS & Automated Multi-Platform Release
This repository includes a GitHub Actions workflow (`.github/workflows/release.yml`). Pushing a version tag automatically builds the Android APK, iOS IPA, and macOS ZIP and publishes a GitHub Release:

```bash
git tag v1.3.0
git push origin v1.3.0
```
