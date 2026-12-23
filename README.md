# SMSFilter

[English](#english)

营销短信、退订提醒天天弹横幅亮屏，或者动不动遇上霸屏的 Class 0 闪信，可又不想直接删掉短信？SMSFilter 在通知层静默拦截命中短信，不弹横幅、不响铃、不亮屏，原短信以未读状态留在「信息」中随时回看；Class 0 闪信弹窗则直接屏蔽。

## 亮点

- **按规则精细过滤**：支持拦截关键词、发件人/号段、放行白名单与 `/正则/` 匹配，白名单优先放行，验证码和快递提醒照常弹出。
- **只拦通知，保留原短信**：普通短信仅静默吞掉通知提醒，不修改系统短信数据库，原短信照常保留未读。
- **屏蔽 Class 0 闪信**：在「规则」中一键开关，直接拦截霸屏弹出的 Class 0 闪信弹窗与提示音，不受白名单影响，也不干扰 USSD 或 SIM 工具包弹窗。
- **拦截留档与命令行诊断**：每次拦截自动记录并标注命中规则，不怕误拦漏看；内置 `smsfilterctl` 支持非交互查状态、切换开关、规则演练与模拟自测，用法见[命令行诊断](#命令行诊断--cli-diagnostics)。

设置入口：「设置」→「短信拦截」，界面见[截图](#截图--screenshots)。

## 兼容环境

- roothide / rootless 越狱，已测 iOS 17.2 + roothide Dopamine 3

## 安装

在 Sileo 或 Zebra 添加源 `https://repo.rusti.cc/ios/`，按越狱类型选择 `SMSFilter (roothide)` 或 `SMSFilter (rootless)`，也可[从源码构建](#从源码构建--build-from-source)。

# English

Tired of promo texts lighting up your screen or full-screen Class 0 flash SMS hijacking your phone, without wanting to delete the messages? SMSFilter silently suppresses matching SMS alerts — no banner, no sound, no screen wake — while keeping messages unread in Messages, and blocks Class 0 flash SMS pop-ups outright.

## Highlights

- **Fine-grained rules**: filter by keywords, sender/number prefixes, priority allowlists, and `/regex/` patterns so verification codes and delivery alerts still come through.
- **Alerts only, messages untouched**: matching texts stay quiet without touching the system SMS database, leaving every message unread in Messages.
- **Block Class 0 Flash SMS**: toggle in Rules to suppress full-screen Class 0 flash SMS pop-ups and alert tones regardless of allowlist, without affecting USSD or SIM Toolkit dialogs.
- **Intercept log & CLI diagnostics**: every suppressed message is logged with its matched rule; includes `smsfilterctl` for non-interactive status inspection, toggle control, rule dry-runs, and self-tests — see [CLI Diagnostics](#命令行诊断--cli-diagnostics).

Entry: Settings → 短信拦截, see [Screenshots](#截图--screenshots).

## Compatibility

- roothide / rootless jailbreak, tested on iOS 17.2 with roothide Dopamine 3

## Install

Add `https://repo.rusti.cc/ios/` in Sileo or Zebra and pick `SMSFilter (roothide)` or `SMSFilter (rootless)`, or [build from source](#从源码构建--build-from-source).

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

## 命令行诊断 / CLI Diagnostics

```bash
smsfilterctl status [limit]                    # 运行态快照、当前配置与最近拦截记录
smsfilterctl selftest                          # 模拟普通短信拦截并校验日志新增
smsfilterctl selftest-class0                   # 模拟 Class 0 闪信拦截并校验日志新增
smsfilterctl set <enabled|blockClass0SMS> on   # 切换总开关或 Class 0 闪信屏蔽开关
smsfilterctl dryrun 10690001 "回复TD退订"       # 用当前生效规则演练发件人与正文
smsfilterctl reset-stats                       # 清零当前进程内决策计数
```
