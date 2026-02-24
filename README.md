# SMSFilter

面向 iOS 越狱环境（支持 roothide / rootless）的短信关键词静默拦截插件。在 `SpringBoard` 通知分发层拦截命中关键词的短信通知，不弹横幅、不响铃、不亮屏，同时保留短信在「信息」App 中的未读状态，不改动系统 `sms.db`。

## 功能说明

- **静默通知拦截**：Hook `SpringBoard` 中的 `BBServer`，拦截 `com.apple.MobileSMS` 命中关键词的通知，无横幅/声音/锁屏提醒，原短信保持未读。
- **关键词管理（流式标签云）**：支持单个添加、批量导入（逗号或换行分隔，自动去重）、点击编辑与一键删除，不区分大小写，同时匹配发件人、副标题与正文。
- **拦截记录查看**：自动记录被拦截的短信（发件人、时间、正文、命中关键词），支持查看全文、复制正文、左滑删除与一键清空，并通过 `bulletinID` 去重避免注销重放导致重复记录。
- **即时生效与自检**：通过 `cfprefsd` XPC 与 Darwin 通知在设置与 `SpringBoard` 间实时同步配置，内置模拟拦截测试。

## 代码结构

- `Tweak.x`：注入 `com.apple.springboard`，Hook `BBServer` 捕获实例并拦截匹配的短信通知，响应 Darwin 通知热重载配置与自检。
- `Common/NXSMSFConfig.{h,m}`：线程安全（`os_unfair_lock` + 串行队列）的配置管理、关键词匹配引擎与拦截日志持久化（`CFPreferences` XPC）。
- `Prefs/`：系统设置偏好面板（`NXSMSFilterPrefs.bundle`）
  - `NXSMSFRootListController.{h,m}`：主开关、规则/记录数量汇总与模拟测试入口。
  - `NXSMSFKeywordsController.{h,m}`：关键词输入、批量导入与自适应换行标签云视图。
  - `NXSMSFLogsController.{h,m}`：拦截记录列表、详情弹窗与实时刷新。
  - `NXSMSFPrefsUI.{h,m}`：弹窗、`PSSpecifier` 与常用 Cell 工厂封装。

## 运行环境

- 测试环境：iPhone 15 Pro，iOS 17.2，roothide Dopamine 3（`arm64e`）。
- 仅注入 `com.apple.springboard`，不注入 `imagent` 或 `MobileSMS`。

## 安装

### 通过 Sileo / Zebra 源安装

添加软件源：

```text
https://repo.rusti.cc/ios/
```

源内同时提供 `SMSFilter (roothide)` 与 `SMSFilter (rootless)`，按越狱环境选择安装。

### 从源码构建

依赖 Theos 及对应 iOS SDK：

```bash
export THEOS=/path/to/theos

# roothide (arm64e)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide

# rootless (arm64)
make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless
```

生成的 `.deb` 位于 `packages/` 目录，安装后注销（Respring）即可生效。
