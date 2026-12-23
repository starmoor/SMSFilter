# SMSFilter 架构地图

SMSFilter 是一个 iOS SpringBoard 短信通知与 Class 0 闪信静默拦截插件：按关键词、发件人/号段与放行白名单（均支持 `/正则/`）拦截 `com.apple.MobileSMS` 通知横幅与提醒，原短信保持未读留在「信息」中；Class 0 闪信支持关闭、按规则拦截与屏蔽全部三档模式，并将拦截记录持久化供设置页与 CLI 查阅。

## 1. 模块定位表

| 路径 | 运行进程 | 职责 |
| --- | --- | --- |
| `Tweak.x` | `SpringBoard` | 注入 `com.apple.springboard`，Hook `BBServer` 拦截普通短信通知，Hook `SBRemoteAlertHandleServer` / `SBRemoteTransientOverlaySession` 拦截 Class 0 闪信；监听 Darwin 通知重载配置、导出运行快照与执行模拟自测 |
| `SMSFilter.plist` | `SpringBoard` | ElleKit / Substrate Filter，限定仅注入 `com.apple.springboard` |
| `Common/STOConfig.{h,m}` | `SpringBoard` + `Preferences` + `CLI` | 配置持久化（`cfprefsd`）、显式契约常量、旧域名与 `blockClass0SMS` 迁移、Darwin 通知封装，并作为引擎与日志存储的线程安全门面 |
| `Common/STOMatchEngine.{h,m}` | `SpringBoard` + `Preferences` + `CLI` | 不可变规则快照：规则校验、批量切分、正则编译、发件人归一化与结构化评估（`STOMatchResult`） |
| `Common/STOClass0Filter.{h,m}` | `SpringBoard` + `Preferences` + `CLI` | Class 0 闪信定义匹配（`CTNotifyUIService` / `STKClass0SMSViewController`）、三档模式评估与 `BSAction.info` XPC 字典（`_address`/`_body`）提取 |
| `Common/STOLogStore.{h,m}` | `SpringBoard` + `Preferences` + `CLI` | `STOLogEntry` 序列化契约、拦截日志串行读写、内存 5s + 持久化前 30 条 `bulletinID` 双层去重 |
| `Prefs/STORootListController.{h,m}` | `Preferences` | 设置主入口（总开关、三类规则计数、Class 0 闪信三档模式选择、拦截记录入口、模拟拦截测试触发与超时反馈） |
| `Prefs/STORulesController.{h,m}` | `Preferences` | 三类规则管理页（通过 `stoListType` 区分），内含流式标签云 `STOTagCloudView` / `STOChipView`、单条/批量添加、编辑与清空 |
| `Prefs/STOLogsController.{h,m}` | `Preferences` | 拦截记录列表页（下拉刷新、Darwin 通知自动刷新、查看全文/复制、按 `entryID` 左滑删除与清空） |
| `Prefs/STOPrefsUI.{h,m}` | `Preferences` | 弹窗、`UITableViewCell` 与 `PSSpecifier` 工厂扩展 |
| `Prefs/STOPrefsPrivate.h` | `Preferences` | `Preferences.framework` 私有头文件声明 |
| `Prefs/entry.plist` | `Preferences` | PreferenceLoader 入口定义（标题「短信拦截」，指向 `SMSFilterPrefs.bundle`） |
| `Tool/main.m` | CLI (`mobile`) | 真机诊断工具 `smsfilterctl`（安装至 `/usr/bin/smsfilterctl`），提供 `status` / `selftest` / `selftest-class0` / `simulate-class0` / `set` / `add-rule` / `reset-stats` / `dryrun` JSON 输出 |
| `Tool/entitlements.plist` | CLI (`mobile`) | `smsfilterctl` 签名权限，含 `com.apple.springboard.activateRemoteAlert` 与 `com.apple.springboard.remote-alert` 以支持真实 XPC 闪信模拟 |
| `Makefile` / `Prefs/Makefile` / `Tool/Makefile` | 构建期 | Theos 双架构构建脚本（roothide `arm64e` / rootless `arm64`） |
| `deploy.sh` | 构建期 | roothide 构建、推包、安装并重启 `Preferences` / `SpringBoard`（优先 `sbreload`） |
| `scripts/diagnose.sh` | 运维/诊断 | 经 `tools/phone-ssh.py` 调用真机 `smsfilterctl`，一键查状态、跑自测、模拟真实闪信、修改配置与规则演练 |

## 2. Hook 清单

**注入目标**：`com.apple.springboard`（配置于 `SMSFilter.plist`）

| 类型 | 类 / 符号 | 方法 / 目标 | 用途 |
| --- | --- | --- | --- |
| ObjC Hook | `BBServer` | `-initWithQueue:` | 捕获 `BBServer` 弱引用（供模拟自测发通知） |
| ObjC Hook | `BBServer` | `-initWithQueue:dataProviderManager:syncService:dismissalSyncCache:observerListener:conduitListener:settingsListener:` | 同上（iOS 17 指定初始化入口） |
| ObjC Hook | `BBServer` | `-publishBulletinRequest:destinations:` | 拦截短信 `BBBulletinRequest` |
| ObjC Hook | `BBServer` | `-_publishBulletinRequest:forSectionID:forDestinations:` | 拦截带显式 `sectionID` 的内部发布入口 |
| ObjC Hook | `BBServer` | `-publishBulletin:destinations:` | 拦截已构建的 `BBBulletin` |
| ObjC Hook | `SBRemoteAlertHandleServer` | `-initWithSessionManager:` | 捕获 `SBRemoteAlertHandleServer` 弱引用，供 Class 0 模拟自测使用 |
| ObjC Hook | `SBRemoteAlertHandleServer` | `-createRemoteAlertHandleContextWithDefinition:configurationContext:` | 拦截 `com.apple.CTNotifyUIService` / `STKClass0SMSViewController` 远程弹窗创建，解析 `BSAction` XPC 载荷并按 `class0Mode` 评估 |
| ObjC Hook | `SBRemoteAlertHandleServer` | `-remoteAlertHandleContextsForDefinition:allowsCreationValue:configurationContext:` | 同上，仅在 `allowsCreationValue` 为真时拦截创建请求，只读查询透传 |
| ObjC Hook | `SBRemoteTransientOverlaySession` | `-activateWithContext:` | 仅在 `class0Mode == all` 时兜底拦截已创建的 Class 0 闪信会话并立即 `invalidate`（`rules` 模式放行防误杀） |

> 增删改 Hook 时必须同步更新本表，便于排查与其他 SpringBoard 通知类插件的冲突。

## 3. 数据与通信边界

### 持久化存储（全部通过 `cfprefsd` XPC，不直接写沙盒文件）
- **配置域**：`com.starmoor.smsfilter`
  - `enabled` (`BOOL`)：总开关，默认 `YES`
  - `class0Mode` (`NSInteger`)：Class 0 闪信拦截模式，`0` 关闭 / `1` 按规则拦截（默认，复用白名单→发件人→关键词，未取到正文时 fail-open 放行）/ `2` 屏蔽全部；自动兼容迁移旧键 `blockClass0SMS`
  - `keywords` (`NSArray<NSString *>`)：正文/发件人拦截关键词或 `/正则/`
  - `senderRules` (`NSArray<NSString *>`)：发件人/号段前缀或 `/正则/`
  - `allowKeywords` (`NSArray<NSString *>`)：放行白名单（最高优先级）
- **日志域**：`com.starmoor.smsfilter.logs`
  - `entries` (`NSArray<NSDictionary *>`)：拦截记录列表，倒序存储，上限 `200` 条
  - 单条字段：`id`、`timestamp`、`sender`、`body`、`matchedKeyword`、`bulletinID`（可选）、`threadID`（可选）
- **诊断状态域**：`com.starmoor.smsfilter.state`
  - `snapshot` (`NSDictionary`)：`SpringBoard` 启动及收到 `dumpState` 通知时写入，包含 `pid`、`startedAt`、`dumpedAt`、`bbServerCaptured`、`remoteAlertServerCaptured`、`enabled`、`class0Mode`、三类规则数、进程生命周期内拦截/Class 0 拦截/放行/未命中/关闭计数及 `lastDecision`（不含正文隐私）
- **历史迁移**：`STOConfig` 初始化时自动从旧域名 `com.nx.smsfilter` / `com.nx.smsfilter.logs` 迁移一次（含早期大写键 `Enabled`/`Keywords`），成功后清除旧域名。

### 跨进程通信（Darwin Notify Center）
| 通知名 | 发送方 | 接收方 | 作用 |
| --- | --- | --- | --- |
| `com.starmoor.smsfilter/prefsChanged` | `Preferences` / `smsfilterctl` | `SpringBoard` | 触发 `reloadConfig` 重新编译规则 |
| `com.starmoor.smsfilter/logsChanged` | `SpringBoard` / `Preferences` | `Preferences` | 刷新主页面计数、日志列表及自测结果弹窗 |
| `com.starmoor.smsfilter/runSelfTest` | `Preferences` / `smsfilterctl` | `SpringBoard` | 构造一条模拟 `BBBulletinRequest` 经 `BBServer` 走真实拦截链路 |
| `com.starmoor.smsfilter/runClass0SelfTest` | `smsfilterctl` / `diagnose.sh` | `SpringBoard` | 构造模拟 Class 0 `SBSRemoteAlertDefinition` 走 `SBRemoteAlertHandleServer` 拦截链路（仅在总开关开启且 `class0Mode != off` 时执行；`rules` 模式下还需至少一条非正则规则） |
| `com.starmoor.smsfilter/dumpState` | `smsfilterctl` / `diagnose.sh` | `SpringBoard` | 将当前内存态与决策统计写入 `com.starmoor.smsfilter.state` 并输出 `[SMSFilter]` 日志 |
| `com.starmoor.smsfilter/resetStats` | `smsfilterctl` / `diagnose.sh` | `SpringBoard` | 清零 `SpringBoard` 进程内决策计数并刷新快照 |

### 系统数据边界
- **不读写 `sms.db` 等系统短信数据库**：普通短信仅在 `SpringBoard` 的 `BBServer` 通知发布环节静默吞掉匹配的通知，原短信由系统正常写入「信息」并保持未读；Class 0 闪信在 `SBRemoteAlertHandleServer` 弹窗创建环节按 `class0Mode` 决定拦截或放行。

## 4. 构建与部署命令

```bash
# roothide (arm64e，默认)
THEOS=~/theos-roothide make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide

# rootless (arm64，自动改写控制文件包名为 com.starmoor.smsfilter.rootless)
THEOS=~/theos-roothide make clean package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless

# 一键编译、推送至真机并重启 Preferences + SpringBoard（roothide）
./deploy.sh

# 真机诊断与回归验证
./scripts/diagnose.sh status                                     # 查包状态、SpringBoard 存活、运行时快照、配置与最近 5 条拦截
./scripts/diagnose.sh selftest                                   # 无 UI 触发普通短信模拟拦截并校验日志新增
./scripts/diagnose.sh selftest-class0                            # 无 UI 触发 Class 0 闪信模拟拦截并校验日志新增
./scripts/diagnose.sh simulate-class0 10086 "测试闪信正文"       # 经真实 XPC 链路触发一次 Class 0 闪信（未命中则真机弹窗）
./scripts/diagnose.sh set class0Mode rules                       # 切换闪信模式（off / rules / all）
./scripts/diagnose.sh add-rule keywords "注意接听"               # 添加规则到 keywords / senders / allow
./scripts/diagnose.sh dryrun 10690001 '回复TD退订'               # 用当前生效规则演练任意发件人与正文
```

> 若本机未在 `~/theos-roothide` 安装 Theos，可通过环境变量 `THEOS=/path/to/theos` 覆盖（`deploy.sh` 会依次探测 `$THEOS` → `~/theos-roothide` → `../../build/tslite/theos`）。

## 5. 硬红线与暗坑

1. **三目标编译共享源码**：`Common/` 同时编译进 `SMSFilter.dylib`（SpringBoard）、`SMSFilterPrefs.bundle`（Preferences）与 `smsfilterctl`（CLI）。各进程内存隔离，任何配置变更必须经 `cfprefsd` 落盘并发送 Darwin 通知同步，不可假设内存单例跨进程共享。
2. **`BBServer` 多次回调必须双层去重**：同一条短信在 `SpringBoard` 往往依次触发 `publishBulletinRequest:` → `_publishBulletinRequest:...` → `publishBulletin:`，日志写入依赖「内存 5 秒去重 + 持久化前 30 条 `bulletinID` 去重」，不可移除。
3. **日志按 `entryID` 删除**：`SpringBoard` 可能在用户浏览记录期间前置插入新记录，左滑删除必须按 `entryID` 查找而非按行号删除。
4. **正则容错不能拖垮 SpringBoard**：规则编译失败（非法正则）时必须安全跳过而非抛异常，避免导致 `SpringBoard` 反复崩溃进入安全模式。
5. **自测 destination 掩码**：`Tweak.x` 中 `kSelfTestDestinations = 14` 在 iOS 17 上验证可用（具体位含义未逐一逆向），升级大版本系统若自测失效需优先排查此值。
6. **发件人归一化**：发件人/号段匹配会剥离空白、连字符、括号及 Unicode 双向控制符，并额外生成去掉 `+86` 前缀的候选串；修改发件人匹配逻辑时需保留双向控制符清理（iOS 电话号码字符串常带隐形方向字符）。
7. **roothide 重启命令**：重启桌面优先用 `sbreload`（避免 `killall SpringBoard` 偶发 SIGSEGV 进入安全模式），随后用 `killall -0 SpringBoard` 验活，勿用 `ldrestart`。
8. **`STKSessionAction` 生命周期与 XPC 边界**：`STKClass0SMSSessionAction` 在 `dealloc` 前必须显式调用 `invalidate`，否则触发 `NSInternalInconsistencyException`；`SBSRemoteAlertHandle` 必须从外部进程（如带 `activateRemoteAlert` entitlement 的 `smsfilterctl`）经 XPC 激活，不可在 SpringBoard 主线程自调。
