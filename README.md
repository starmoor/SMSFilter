# SMSFilter

[English](#english)

营销短信、退订提醒天天弹横幅、亮屏，可又不想直接删掉？SMSFilter 按关键词静默拦截短信通知——不弹横幅、不响铃、不亮屏，短信本身仍以未读状态留在「信息」里，随时可回看。

## 亮点

- **按内容精准拦截**：相比于专注模式，按关键词来进行更准确的拦截，验证码和快递提醒照常弹出。
- **只拦通知，不动原短信**：命中规则的短信不再打扰，原短信照常保留未读。
- **屏蔽 Class 0 闪信**：一键拦截霸屏弹出的 Class 0 闪信并静默留档，不影响 USSD 与 SIM 工具包弹窗。
- **灵活规则与拦截记录**：支持拦截关键词、发件人/号段、放行白名单及正则表达式（`/正则/`），白名单优先放行；每次拦截自动留档并标注命中规则，不怕误拦漏看。

设置入口：「设置」→「短信拦截」（见[截图](#截图--screenshots)）。

## 兼容环境

- roothide / rootless 越狱（已测 iOS 17.2，roothide Dopamine 3）

## 安装

在 Sileo / Zebra 添加源 `https://repo.rusti.cc/ios/`，按越狱类型选择 `SMSFilter (roothide)` 或 `SMSFilter (rootless)`，也可[从源码构建](#从源码构建--build-from-source)。

# English

Tired of promo texts lighting up your screen, but don't want to delete them? SMSFilter silently suppresses matching SMS notifications — no banner, no sound, no screen wake — while keeping the messages unread in Messages.

## Highlights

- **Content-based filtering**: compared to Focus Mode, keyword matching filters far more accurately — verification codes and delivery alerts still pop up as usual.
- **Silences alerts, keeps messages**: matching texts stay quiet without touching the messages themselves.
- **Block Class 0 Flash SMS**: suppresses full-screen Class 0 flash SMS pop-ups and logs them silently, without affecting USSD or SIM Toolkit dialogs.
- **Flexible rules & intercept log**: supports keywords, sender/number prefixes, priority allowlists, and regex (`/pattern/`); every suppressed message is logged with its matched rule so nothing slips through unnoticed.

Entry: Settings → 短信拦截 (SMS Filter) (see [Screenshots](#截图--screenshots)).

## Compatibility

- roothide / rootless jailbreak (tested on iOS 17.2, roothide Dopamine 3)

## Install

Add `https://repo.rusti.cc/ios/` in Sileo / Zebra and pick `SMSFilter (roothide)` or `SMSFilter (rootless)`, or [build from source](#从源码构建--build-from-source).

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
