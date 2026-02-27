# SMSFilter

[English](#english)

营销短信、退订提醒天天弹横幅、亮屏，可又不想把它们直接删掉？SMSFilter 在系统通知分发层按关键词静默拦截短信通知：不弹横幅、不响铃、不亮屏，短信本身仍以未读状态留在「信息」里，随时可以回看。

## 功能

- **只拦通知，不动短信**：命中关键词的短信不再提醒，原短信保持未读，不修改 `sms.db`。
- **关键词管理**：标签云展示，支持批量导入（逗号或换行分隔、自动去重）、点按编辑、一键删除；匹配发件人、副标题与正文，不区分大小写。
- **拦截记录**：记下每条被拦截短信的发件人、时间、正文和命中的关键词，可查看全文、复制、左滑删除。
- **即改即生效**：设置页的改动实时同步到 SpringBoard，无需注销；内置模拟拦截测试，一键确认是否正常工作。

入口：系统「设置」→「短信拦截」（见[截图](#截图--screenshots)）。

## 运行环境

- 支持 roothide 与 rootless 越狱。
- 已测试：iPhone 15 Pro，iOS 17.2，roothide Dopamine 3。
- 仅注入 SpringBoard，不注入 `imagent` 或「信息」App。

## 安装

在 Sileo / Zebra 添加软件源 `https://repo.rusti.cc/ios/`，按越狱类型选择 `SMSFilter (roothide)` 或 `SMSFilter (rootless)`。也可以[从源码构建](#从源码构建--build-from-source)。

# English

Tired of promo texts lighting up your screen, but don't want to delete them? SMSFilter silently suppresses SMS notifications that match your keywords at the system notification layer: no banner, no sound, no screen wake. The messages themselves stay unread in Messages, so nothing is lost.

## Features

- **Silences notifications, keeps messages**: matching texts never alert you, but stay unread in Messages. `sms.db` is never touched.
- **Keyword management**: tag-cloud view with bulk import (comma or newline separated, auto-deduplicated), tap to edit, one-tap delete. Matches sender, subtitle and body, case-insensitive.
- **Intercept log**: records sender, time, body and matched keyword for every suppressed text. View in full, copy, or swipe to delete.
- **Live updates**: changes in Settings reach SpringBoard instantly, no respring needed. A built-in self-test confirms filtering works end to end.

Entry: Settings → 短信拦截 (SMS Filter) (see [Screenshots](#截图--screenshots)).

## Requirements

- roothide or rootless jailbreak.
- Tested on iPhone 15 Pro, iOS 17.2, roothide Dopamine 3.
- Injects into SpringBoard only — not `imagent` or Messages.

## Install

Add the repo `https://repo.rusti.cc/ios/` in Sileo / Zebra and pick `SMSFilter (roothide)` or `SMSFilter (rootless)` for your jailbreak. Or [build from source](#从源码构建--build-from-source).

---

## 截图 / Screenshots

<img src="docs/screenshot.png" width="320" alt="SMSFilter 设置界面">

## 从源码构建 / Build from Source

需要 Theos 及对应 iOS SDK / Requires Theos and an iOS SDK:

```bash
export THEOS=/path/to/theos

# roothide (arm64e)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide

# rootless (arm64)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

`.deb` 输出在 `packages/`，安装后注销一次即可生效 / The `.deb` lands in `packages/`; respring once after installing.
