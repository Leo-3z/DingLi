# 钉历 DingLi

一个原生 SwiftUI 日历与 WidgetKit 桌面小组件 App，面向想要在 iPhone 主屏幕直接查看钉钉日程的用户。最低系统为 iOS 17。

![钉历今天、月历、Agent、主动服务、设置与主动通知完整功能预览](preview.png)

## 产品功能展示

<p align="center">
  <img src="docs/images/today.png" width="200" alt="今日时间线与班次" />
  <img src="docs/images/month.png" width="200" alt="月历与彩色班次" />
  <img src="docs/images/agent-chat.png" width="200" alt="Agent 工具卡片与 Markdown" />
  <img src="docs/images/agent-welcome.png" width="200" alt="Agent 欢迎页与快捷问题" />
</p>

<p align="center">
  <img src="docs/images/proactive-settings.png" width="200" alt="主动 Agent 服务设置、提醒时间与任务管理" />
  <img src="docs/images/proactive-agent.png" width="200" alt="通过自然语言调整主动服务并确认保存" />
  <img src="docs/images/settings.png" width="200" alt="设置与同步中心" />
  <img src="docs/images/notifications.png" width="200" alt="主动排班通知设置" />
</p>

<p align="center">
  今天 · 月历 · Agent 工具卡片 · Agent 欢迎页 · 主动服务设置 · Agent 主动设置确认 · 设置 · 主动通知
</p>

## 已实现

- 今日时间线：周日期条、进行中/下一项高亮、全天与跨天日程、地点、会议链接、参与人数、重复标识。
- 动态“今天”：启动、回到前台、跨日通知、系统时间变化和每分钟检查都会更新日期；“回到今天”始终跟随系统日期并触发当天数据刷新。
- 月历：42 天月网格、日程圆点、按日查看与“回到今天”；日期标题保留数字年份并去掉“年”字符号，例如 `2026 · 12月`。
- 日程详情：时间、时长、地点（跳转 Apple 地图）、钉钉会议链接、备注、组织者、参与人状态。
- 钉钉考勤班次：每日班次名称、上下班时段、跨天班次、多卡段、午休时段和计划工时，同时显示在今日页、月历日期格与桌面小组件。
- 班次语义色：早班为绿色、中班为橙色、晚班/夜班为靛紫色、排休为灰蓝色，主应用和小组件保持一致。
- 图片 OCR 导入：服务器不可用时，可从相册选择钉钉排班截图，本机识别后逐天校对；也可完全手动录入班次。
- 写入系统日历：将钉钉或示例日程一键加入默认系统日历，并附带提前 15 分钟提醒。
- 三种数据源：
  - 钉钉日历 CalDAV 直连；
  - 系统日历 EventKit 读取，可逐个选择要显示的日历；
  - 内置示例数据。
- 桌面小组件：小、中、大三种尺寸，以及锁屏单行、矩形、圆形组件。
- 六套主题配色：森绿、海蓝、暖橙、莓红、琥珀、靛青；主应用和小组件同步切换并持久化。
- Agent 双连接模式：默认使用 API Key 直连，无需部署服务器；也可切换到自建 Node.js 代理。支持 OpenAI、通义千问、DeepSeek、自定义 OpenAI 兼容接口，以及代理模式下的 Anthropic。
- Agent 直连安全：个人 API Key 按服务商存入 Keychain，仅通过 HTTPS 直发模型服务商；代理模式改由服务端环境变量保存模型密钥，iOS 不上传个人 Key。
- Agent 图片理解：每次可附最多 3 张图片；图片在本机缩放并重新编码后发送给当前多模态模型，可结合日程和钉钉排班回答，也支持只发图片不输入文字。
- Agent 对话体验：支持 Markdown、代码块、工具调用状态，以及排班、日程、周排班、休息日和周摘要结果卡片。
- Agent 隐私边界：云端授权默认关闭；直连模式的个人 API Key 按服务商存入 Keychain 并只通过 HTTPS 直发模型服务商；代理模式不上传个人 API Key。模型只收到当前问题所需的精简工具结果。
- Agent 故障隔离：代理不可用只影响对话页，不会改动或阻断原有日历、排班、OCR、小组件与同步。
- Siri 与快捷指令：通过 App Intents 查询今天的排班、明天的排班、指定日期排班、今天日程、指定日期日程、下一个休息日和本周排班；直接读取现有 App Group 快照。
- 本地日程：月历可新建、查看、编辑和删除钉历本地日程，支持全天、地点、备注、提醒预设与自定义提前时间。
- 本地排班覆盖：月历长按日期可快速改为早班、中班、晚班或休息，独立 `LocalShiftOverride` 不改动钉钉原始数据，并支持恢复、查看原始排班和调整具体时段。
- 主动通知：设置中可开启每日排班提醒、自定义时间，默认 20:30；通知内容同时显示最终排班的当日和次日信息，点击可进入对应日期。
- 主动 Agent：统一管理每日摘要、上班前提醒、日程临近、排班变化、日程冲突、每周总结和反馈降噪；固定规则完全在本地运行，自然语言设置需用户确认。
- 深链：点击小组件中的具体日程可打开 App 并定位到该日程。
- 后台刷新：`BGAppRefreshTask` 定期拉取，主应用回到前台时也会做节流同步。
- 安全：钉钉 CalDAV 专用密码只存 Keychain；小组件只读取 App Group 里的只读日程快照。

## 钉钉同步方案

当前版本采用两条可落地的移动端链路。

### 1. 钉钉 CalDAV 直连（主方案）

用户在钉钉里生成 CalDAV 专用凭据后填入「设置 → 钉钉日历」：

1. 钉钉 → 日历 → 设置 → CalDAV 同步。
2. 选择 Android 设备并生成用户名、专用密码和服务器地址。
3. 服务器默认填 `https://calendar.dingtalk.com/dav/`。

客户端会先做 CalDAV 服务发现，再读取主目录与日历集合：

```text
PROPFIND current-user-principal / calendar-home-set
  → calendar-home-set
  → PROPFIND Depth: 1（发现 VEVENT 日历）
  → REPORT calendar-query
  → 若服务器拒绝 calendar-query，则降级为
    PROPFIND Depth: 1 + REPORT calendar-multiget + GET
```

钉钉服务器根路径不是 CalDAV，默认地址必须落到 `/dav/`。客户端对 `calendar.dingtalk.com` 根地址会自动补全 `/dav/`，也会尝试 `/.well-known/caldav`。

### 2. 系统日历（兼容方案）

若用户已把钉钉或其他日历接入 iOS 系统日历，可以直接授权「完全访问」，由 EventKit 读取。这个模式不需要保存额外密码，也适合混合显示 iCloud、Exchange 与钉钉日程。

### 为什么没有把 OAuth AppSecret 放进 App

钉钉新版日历接口支持第三方个人应用的用户 token，入口是：

- `GET https://api.dingtalk.com/v1.0/calendar/users/{userId}/calendars`
- `GET https://api.dingtalk.com/v1.0/calendar/users/{userId}/calendars/primary/events`

但正式 OAuth 流程需要保护 Client Secret、交换并刷新用户 token，通常应放在服务端或可控网关中，不能硬编码进 IPA。当前工程没有绑定任何示例密钥，因此先用钉钉客户端提供的 CalDAV 专用凭据完成端到端同步。

如果产品进入商用阶段，推荐新增一个很小的服务端网关：

1. 服务端保存 AppKey / AppSecret。
2. iOS 通过钉钉 OAuth 取得授权码并交给服务端换取用户 token。
3. 服务端调用 `ListCalendars` / `ListEvents`，输出与本工程 `CalendarSnapshot` 等价的 JSON。
4. App 用服务端网关替换 `CalDAVService`，小组件、UI 和共享存储无需重写。

钉钉新版接口文档：[查询日程列表](https://open.dingtalk.com/document/development/query-an-event-list)。

## 钉钉考勤排班班次

考勤排班不是日历 VEVENT，钉钉 CalDAV 专用凭据无法读取。官方排班接口仅支持企业内部应用或第三方企业应用；当前接口实际要求 `qyapi_attendance_group_manage`，建议同时开通 `qyapi_attendance_group_read` 和 `qyapi_base`。权限审批通过后需要发布应用新版本，并重新获取企业 `access_token`。

当前工程提供两种接入方式，最终都会写入 `CalendarSnapshot.attendanceShifts`：

### 1. HTTPS 网关（推荐，可长期自动刷新）

`Bridge/dingtalk-shift-gateway.mjs` 是无第三方依赖的 Node.js 18+ 网关：

- 服务端保存 `AppKey / AppSecret`。
- 自动获取并刷新企业 `access_token`。
- 调用 `topapi/attendance/schedule/shift/listbydays` 获取每日 `shift_names / shift_ids`。
- 调用 `topapi/attendance/shift/query` 补齐上下班时段、跨天标记、休息时段和工时。
- 返回 App 可识别的标准 `shifts` JSON。

部署说明和接口格式见 [Bridge/README.md](Bridge/README.md)。App 内进入「设置 → 考勤班次 → 配置钉钉排班」，选择「HTTPS 网关」，填写网关 URL、Bearer Token、员工 userId 和操作人 userId。

### 2. 官方接口直连（适合临时验证）

App 内选择「官方接口直连」，填写：

- 企业内部应用的企业级 `access_token`
- 员工 `userId`
- 有考勤查询权限的 `op_user_id`

App 会直接调用钉钉官方排班列表与班次详情接口，AppSecret 不会保存在 App 中。但企业 access token 通常约 2 小时过期，过期后需要重新填写，因此长期使用建议网关模式。

班次展示范围：

- 今日页：班次名称、上下班时间、工时、休息时段，可点开查看多卡段详情。
- 月历：每天显示蓝色班次徽标，排休显示金色“休”。
- 桌面与锁屏小组件：最小尺寸优先显示最近最多两天班次（今天/明天或下一个有排班的日期），中/大尺寸显示今日班次、周日期条徽标与日程时间线。
- 同步失败时保留上次成功班次，不会清空已同步的日历事件。

> 当前同步的是计划班次，不包含实际打卡、迟到、早退或缺卡结果。

### 3. 图片识别导入与手动编辑（离线兜底）

App 的「设置 → 考勤班次」始终提供「识别图片 / 手动编辑班次」入口：

- 使用 `PhotosPicker` 选择排班截图，不需要把图片上传到外部服务。
- 使用 Apple Vision 在本机做简体中文/英文 OCR。
- `ShiftOCRParser` 会尝试识别日期、早班/晚班/夜班/A班、排休、起止时间、次日跨天、午休/休息时段和自定义班次名。
- 识别结果进入可编辑表单，可修改日期、班次名称、排休状态、多卡段、次日结束、休息时段，也可增加或删除任意一天。
- 内置早班、中班、晚班三套可编辑时间模板；既可按照班次名称批量套用到全部日期，也可选择“全部/早班/中班/晚班”一次覆盖多天的统一时段。
- 保存后切换到「图片识别」排班来源，替换相同日期的现有班次，并立即刷新月历、今日页和桌面小组件。
- 日历刷新不会覆盖图片导入的班次；重新配置官方接口或 HTTPS 网关后才会切回网络同步。

## Agent 多模型与图片理解

<p align="center">
  <img src="docs/images/agent-welcome.png" width="260" alt="钉历 Agent 欢迎页与快捷入口" />
  <img src="docs/images/agent-chat.png" width="260" alt="工具状态、Markdown 与排班日程结果卡片" />
  <img src="docs/images/agent-direct-settings.png" width="260" alt="API Key 直连与多模型设置" />
</p>

<p align="center">
  Agent 欢迎页与快捷入口 · 工具状态与结果卡片 · API Key 直连与多模型设置
</p>

「Agent」标签页不会直接访问钉钉服务器，也不会把完整日历快照上传到云端：

1. 用户手动开启「云端查询授权」，默认选择「API Key 直连」，填写模型服务商、Base URL、模型名称和 Keychain 中的个人 API Key；授权默认关闭。
2. 直连模式由 iOS 直接调用 OpenAI Chat Completions 兼容接口，支持文本、图片和 Tool Calling。需要时可在设置中切换到「自建服务器代理」，填写代理地址与令牌。
3. 输入区可选择最多 3 张图片。App 在本机将图片缩放到最长边不超过 1600 px 并重新编码为 JPEG，单张不超过 2 MB、总量不超过 5 MB。
4. 直连模式由 `AgentDirectClient` 在 iOS 本地发送请求并维护会话；代理模式继续由 Node.js Provider 网关适配 OpenAI Responses、Anthropic Messages 和各兼容服务。
5. iOS 在本机对当前内存中的 `CalendarSnapshot` 执行只读工具，只回传该次查询所需的精简结果；最多执行 5 轮工具调用后停止。
6. 代理认证失败、API Key 无效、上下文过期、超时或断网时只在对话页显示错误；原有日历快照保持不变。

只读工具固定为：

- `query_date_events`：查询指定日期日程；
- `query_date_shift`：查询指定日期排班；
- `query_upcoming_week`：查询从指定日期开始的 7 天；
- `query_next_rest_day`：在当前缓存快照中查找未来最多 60 天的下一个休息日；
- `generate_weekly_summary`：生成 7 天确定性工作摘要。

主应用没有注册任何创建、修改或删除工具的路径。系统提示、工具清单和只读策略由服务端固定；`provider`、`model`、`baseURL` 允许用户选择，但客户端仍不能覆盖 `tools`、`systemPrompt` 或注入新动作。

### 启动 Agent 代理

代理位于独立的 `AgentBackend/`，与现有钉钉排班网关 `Bridge/dingtalk-shift-gateway.mjs` 分离：

```bash
cd AgentBackend
npm install
cp .env.example .env
npm test
npm start
```

`AgentBackend` 是可选的，只有切换到代理模式才需要部署。`.env` 中 `AGENT_PROXY_TOKEN` 为必填，`OPENAI_API_KEY`、`ANTHROPIC_API_KEY`、`QWEN_API_KEY`、`DEEPSEEK_API_KEY`、`OPENAI_COMPATIBLE_API_KEY` 是代理服务端使用的模型密钥。iOS 代理模式不会把用户个人 API Key 发给代理。默认监听 `127.0.0.1:8788`；部署到 HTTPS 反向代理后，在 App 的代理配置中填写基础地址，例如 `https://agent.example.com`。

详细接口、安全规则和部署说明见 [AgentBackend/README.md](AgentBackend/README.md)。

## Siri 与快捷指令

项目使用 iOS 17 的 App Intents 与 `AppShortcutsProvider`，没有复制排班数据，Intent 直接通过现有 `SharedStore` 读取 App Group 中的 `CalendarSnapshot`：

- 查询今天的排班；
- 查询明天的排班；
- 查询指定日期的排班；
- 查询今天的日程；
- 查询指定日期的日程；
- 查询下一个休息日；
- 查询本周排班。

可用的中文快捷短语包括“查询钉历明天的排班”“钉历明天几点上班”“钉历下一个休息日是什么时候”“查询钉历今天的日程”等。Intent 设置 `openAppWhenRun = false`，App 未打开时也能读取已同步共享快照。

Siri 回答只读取真实同步数据。快照尚未同步、仍为示例数据或没有对应记录时会明确说明，不会用示例数据冒充真实结果。iOS 不允许在 App Shortcut 短语中直接插入 `Date` 参数，因此指定日期快捷指令使用“查询钉历指定日期的排班/日程”，由 Siri 追问日期或在快捷指令 App 中选择日期。

## 本地日程、手动排班与通知

### 本地日程

月历顶部新增“添加日程”入口。日程保存在现有 `CalendarSnapshot.events`，来源标记为 `EventSourceKind.local`，与 `.dingTalkCalDAV`、`.systemCalendar` 和示例数据明确区分。支持标题、开始/结束日期时间、全天、地点、备注和提醒时间。本地日程可以编辑、删除，也可继续使用现有“添加到系统日历”动作，由 `EventKitService` 申请权限并写入默认系统日历。

### 手动班次覆盖

长按月历日期格会显示原生快捷菜单，可改为早班、中班、晚班、休息，或恢复原始排班。手动结果保存为独立的 `LocalShiftOverride`，钉钉同步仍更新原始 `CalendarSnapshot.attendanceShifts`，最终展示统一使用：

```text
FinalSchedule = LocalShiftOverride ?? DingTalkSchedule
```

月历、今日页、班次详情、Widget、Agent、Siri 和通知都读取最终排班。手动日期带小型铅笔标识，班次详情可同时查看当前实际班次与钉钉原始班次。已有同班次模板时复用其时段、休息和工时；否则使用默认早班 07:00–15:00、中班 15:00–23:00、晚班 23:00–次日 07:00、休息。非休息班次可继续调整每个上下班卡段。

### 每日排班通知

“设置 → 主动通知”打开独立通知页面。首次开启请求系统权限，默认时间为 20:30，可自定义并立即重排。通知内容示例：

```text
每日排班提醒
今天：早班 09:00-18:00
明天：休息
```

没有数据时显示“暂无排班数据”；休息日显示“休息”；时段未同步时只显示班次名称。通知由 `UNUserNotificationCenter` 按未来 30 天逐日调度单次本地通知，每次同步、手动修改班次或修改时间都会替换待处理请求，避免重复注册。通知 `userInfo` 携带日期，点击后进入今日页对应日期。

### 主动 Agent 架构

“设置 → 主动服务”提供统一主动设置和任务管理：

- `ProactiveSettings` / `UserDefaultsProactiveSettingsStore`：保存开关、每日摘要时间、上班前分钟数、各任务开关、周总结时间、休息日静音和反馈分数。
- `ProactiveTaskManager`：把设置映射为可查看、暂停、恢复、删除和重置的主动任务。
- `ScheduleMonitor`：比较同步前后的钉钉原始排班，识别新增、删除、班次变化、时间变化、工作/休息切换，并标记被 `LocalShiftOverride` 覆盖的变化。
- `CalendarMonitor`：识别定时日程与最终排班卡段重叠，支持跨天班次。
- `ProactiveInsightEngine`：本地确定性分析，包括上下班时间差、次日休息、连续工作、日程过满、临近日程、冲突、下周预览和反馈降噪。
- `ProactiveNotificationPlanner` / `ProactiveAgentCoordinator`：统一生成和去重本地通知；关闭主动服务时立即清除主动待处理请求。
- `UNProactiveNotificationScheduler`：使用 `UNUserNotificationCenter` 调度未来 30 天内的摘要、周总结、上班前和日程提醒，变化/冲突等即时洞察使用一次性通知。

Agent 新增 `query_proactive_settings` 与 `propose_proactive_settings` 工具。自然语言调整提醒时间、上班前分钟数、排班变化、冲突、周总结或休息日提醒时，只会生成确认提案；确认后才写入本地主动设置。通知上的“有帮助 / 不需要”反馈会保存在本地，低价值提醒连续被否定后自动降频，高优先级冲突与排班变化不受降噪影响。

以下能力完全在 iPhone 本地完成：固定时间通知、班次/日程变化检测、冲突和连续工作分析、每日/每周通知、去重、反馈学习、排班覆盖优先级和本地反馈操作。自然语言理解和设置提案需要现有的 AI Provider；没有网络或 AI API 不可用时，本地通知和本地分析仍正常工作。

## 打开与运行

### 没有 iOS 模拟器 Runtime 或真机时

工程已支持 Mac Catalyst 本地运行，这也是当前这台机器上可以立即使用的目标：

1. 用 Xcode 打开 `DingLi.xcodeproj`。
2. 顶部运行目标选择 **My Mac (Mac Catalyst)**。
3. 直接按 `⌘R`。Catalyst 使用本地临时签名，不要求登录开发团队，也不需要安装 9 GB 的 Simulator Runtime。

该运行路径会自动去掉仅用于 iOS App Group 的 entitlement，保留主应用全部界面、同步与详情功能。若 Data Protection Keychain 因本地临时签名返回 `-34018`，密码会改存系统登录钥匙串，仍由 macOS Keychain 加密。要验证 iPhone 主屏幕小组件和 App Group 共享，仍应使用 iPhone 模拟器或真机。

### 使用 iPhone 模拟器

如果 Xcode 报 `No supported iOS devices are available`，并且 `xcrun simctl list runtimes` 为空，说明这台机器尚未安装模拟器 Runtime：

1. 打开 Xcode → Settings → Components。
2. 安装与当前 Xcode 匹配的 iOS Simulator Runtime。
3. 安装完成后，在 `Window → Devices and Simulators` 新建一个 iPhone 模拟器。
4. 回到工程，把顶部运行目标改为该 iPhone，再按 `⌘R`。

也可以在终端启动下载：

```bash
xcodebuild -downloadPlatform iOS -architectureVariant arm64
```

### 使用真机

1. 用 Xcode 打开 `DingLi.xcodeproj`。
2. 在 `DingLi` 与 `DingLiWidget` 两个 Target 的 Signing & Capabilities 中选择同一开发团队。
3. 当前工程已经配置为本机 Personal Team `5V6JYYCX4V` 使用的唯一标识：
   - App Bundle ID：`com.leo.dingli.5v6jyycx4v`
   - Widget Bundle ID：`com.leo.dingli.5v6jyycx4v.widget`
   - App Group：`group.com.leo.dingli.5v6jyycx4v`
4. 如果要换到其他开发团队，需要同步修改：
   - `Config/DingLi.entitlements`
   - `Config/DingLiWidget.entitlements`
   - `Shared/CalendarModels.swift` 中的 `SharedConfig.appGroupID`
   - `DingLi` 与 `DingLiWidget` 的 Bundle Identifier 和 Team
5. 如需修改后台任务标识，同步更新 `SharedConfig.refreshTaskIdentifier` 和 `Config/DingLi-Info.plist`。
6. 选择 `DingLi` Scheme 和已连接的 iPhone 运行。
7. 先在 App 的「设置」页连接钉钉 CalDAV 或授权系统日历，再回到主屏幕添加「钉历 · 日程」小组件。

> 真机最能反映小组件、App Group 与后台刷新的真实行为。CalDAV 测试账号不随工程提供，连接测试需要你自己的钉钉专用凭据。

## 测试

`DingLiTests` Target 不依赖宿主 App，覆盖：

- iCalendar 折行、时区、全天、取消状态、地点、备注、组织者、参与人和会议链接解析。
- `DAILY / WEEKLY / MONTHLY` 重复规则、`COUNT / UNTIL / BYDAY / EXDATE`、单次改期覆盖。
- CalDAV 地址规范化、HTTPS 限制、`multistatus` XML 与 `calendar-multiget` 请求。
- 钉钉排班列表与班次详情归一化、跨天夜班、多卡段、休息时段、排休和网关 JSON。
- 排班截图文字解析：多行/单行日期、班次名、跨天夜班、午休、排休和自定义班次名。
- Agent 只读工具：日期校验、隐私字段过滤、7 天顺序、下一个休息日、确定性周摘要、无结果提示和非法工具拒绝。
- Agent 会话与配置：授权门禁、默认直连、按服务商保存 API Key、直连文本/图片/Tool Calling、多轮会话续链、代理模式密钥隔离、5 轮上限和网络故障隔离。
- Siri 本地查询：今天/明天/指定日期排班、今天/指定日期日程、下一个休息日、本周排班，以及示例数据和未同步状态隔离。
- 本次增量功能：本地日程创建/编辑/删除、四种手动班次覆盖、同步冲突隔离、恢复原始排班、跨天班次、Widget/Agent 最终排班、通知计划与开关/时间/跳转、Agent 确认后写入。
- 主动 Agent：自然语言设置解析、任务启停/删除、排班变化检测、手动覆盖隔离、日程冲突、跨天班次、每日摘要时间差、通知去重、主动服务关闭清理和反馈降噪。
- iOS 图片处理：大图缩放、JPEG 归一化、单张大小上限与非法图片拒绝。

共 58 个跨平台 Swift 核心测试和 2 个 iOS 图片处理测试，共 60 个 XCTest；`AgentBackend` 另有 15 个 Node.js 代理测试，覆盖 5 类服务商、图片能力边界、会话过期、只读/查询/确认型工具策略和密钥隔离，全部使用模拟上游，不消耗真实 API 额度。也可以在 Xcode 中按 `⌘U` 运行整个 `DingLiTests` Target。

## 工程结构

```text
DingLi/
├── Shared/
│   ├── CalendarModels.swift       数据模型、设置、共享常量
│   ├── AttendanceShiftModels.swift 考勤班次模型与钉钉 JSON 归一化
│   ├── ShiftOCRParser.swift      截图 OCR 文本到班次的规则解析
│   ├── SharedStore.swift          App Group 快照存储
│   ├── DateHelpers.swift          周/月网格与中文日期格式
│   ├── ICSParser.swift            iCalendar 解析
│   ├── RecurrenceExpander.swift   RRULE 展开与改期覆盖
│   ├── CalDAVSupport.swift        HTTP、WebDAV XML、请求模板
│   ├── AgentCalendarTools.swift   只读查询与隐私最小化 DTO
│   ├── CalendarVoiceQueryService.swift Siri 本地中文查询
│   ├── LocalShiftOverride.swift   手动排班覆盖与最终排班解析
│   ├── DailyShiftNotificationModels.swift 通知计划与状态管理
│   ├── LocalEventStore.swift      本地日程校验与增删改
│   └── DemoData.swift             动态示例日程
├── DingLi/
│   ├── AppModel.swift             同步协调与界面状态
│   ├── AppDelegate.swift          后台刷新注册
│   ├── Agent/                     Agent 模型、直连/代理客户端、Markdown、工具卡片与界面
│   ├── Intents/                   Siri App Intents 与 App Shortcuts
│   ├── Views/                     今日、月历、设置、OCR 校对与班次编辑
│   └── Services/                  Keychain、EventKit、CalDAV、钉钉排班、Vision OCR
├── AgentBackend/                  Node.js + TypeScript 多模型 Provider 代理
├── DingLiWidget/
│   ├── CalendarTimelineProvider.swift
│   ├── CalendarWidgetViews.swift
│   └── DingLiWidgetBundle.swift
├── DingLiTests/
├── Bridge/                        钉钉考勤排班 HTTPS 网关
├── Config/
└── Resources/
```

## 设计取舍

- 视觉以暖白/系统分组背景、深绿主色、珊瑚色“进行中”状态为主，不依赖第三方 UI 库。
- 普通日程采用单层列表；只有 Widget 本身和日程条目是独立承载单元，避免多层卡片堆叠。
- 查询窗口为过去 14 天到未来 120 天，足以覆盖月历翻页、小组件周条和跨月日程。
- CalDAV 单日历最多读取 600 个资源，并分块执行 `calendar-multiget`，避免一次请求过大。
- 小组件不会联网。App 同步后写入快照并调用 `WidgetCenter.reloadAllTimelines()`，Widget 再按事件开始/结束时间生成时间线条目。

## 已知限制

- 钉钉 CalDAV 入口属于客户端提供的同步能力，不是稳定的公开 REST 契约；若钉钉调整认证、目录结构或请求类型，需要更新 `CalDAVService`。
- iOS 决定后台刷新实际发生时间；系统省电模式或长期不使用时可能延后。App 回到前台和手动下拉会立即同步。
- 小组件时间线策略设为约 30 分钟刷新一次，并在已知日程开始/结束时额外切点。
- 要把日程写回钉钉、响应邀请或同步忙闲状态，需要正式的服务端 OAuth 网关；当前版本是只读聚合与系统日历写入。
- 考勤排班需要企业内部应用的 `qyapi_attendance_group_manage` 权限（并建议开通 `qyapi_attendance_group_read`、`qyapi_base`）；第三方个人应用没有该权限，不能仅靠个人 Apple ID 或 CalDAV 账号开通。
- 图片 OCR 依赖截图清晰度和版式；识别不确定的日期或时段需要在保存前通过编辑表单手动修正。
- 工程使用示例 Bundle ID 和开发团队占位，归档前必须替换为自己的签名配置。
- Mac Catalyst 目标用于本地快速运行和无 Runtime 环境验证；发布 App Store 时仍应使用自己的开发团队和 iOS 签名配置。
- 默认 API Key 直连不需要部署服务器；自建代理模式才需要配置 `AgentBackend`。两种连接模式可自由切换并分别保留配置。
- Agent 的普通查询保持只读；班次修改和主动服务设置通过“提案 + 用户确认”执行，不能直接改写钉钉原始排班、创建或删除日历事件，也不能自行触发钉钉同步。
- 直连模式目前支持 OpenAI 和 OpenAI 兼容 Chat Completions 格式；Anthropic 原始 Messages API 仅在代理模式提供。DeepSeek、通义千问和自定义兼容接口均可直连。
- 代理模式中 Anthropic、DeepSeek 和 OpenAI 兼容服务商的上下文保存在代理内存中，有效期约 20 分钟；代理重启或上下文过期后需要开启新对话。
- DeepSeek 官方文本模型不支持图片输入，选择 DeepSeek 时图片入口会禁用，直连和代理都会拒绝图片请求；需要视觉兼容端点时可改用“OpenAI 兼容接口”。
- 图片理解取决于所选模型是否支持视觉输入；自定义兼容接口必须是 HTTPS 公网地址，不能指向 localhost 或内网。
- Siri 快捷短语的发现和自然语言解析由系统控制，首次安装后可能需要等待 Shortcuts 索引；本工程已验证 App Intents 元数据导出和本地查询逻辑，但无法在命令行环境代替真机麦克风完成 Siri 语音识别测试。
- iOS 17 的 `AppShortcutsProvider` 不支持把 `Date` 直接插入快捷短语，因此任意日期查询通过 Siri 日期追问或快捷指令 App 的日期参数完成。
- 每日排班通知按未来 30 天逐日调度；若用户长期不打开 App 也不触发后台刷新，30 天后需要重新打开 App 才会继续补充后续日期。这是为了每天使用最新最终班次内容而避免使用静态循环通知。
- 本地日程默认保存在钉历共享快照；如需进入系统日历，使用详情页的“添加到系统日历”，由 EventKit 权限控制写入。编辑或删除钉历本地日程不会反向修改已经复制到系统日历的事件。
- Agent 的班次修改只生成覆盖建议，必须在 App 中点击确认后执行；它不会直接改写钉钉原始数据，也不能写入或删除日历事件。
- 主动 Agent 的规则分析、变化检测、冲突检测、摘要和本地通知不需要服务器。自然语言设置和可能的未来云端深度分析仍需现有 AI Provider；无网络时不会生成新的自然语言设置提案，但既定本地提醒继续生效。
- iOS 精确后台执行时间由系统决定。主动 Agent 不依赖 `BGTaskScheduler` 准时唤醒，固定时间提醒由 `UNUserNotificationCenter` 调度；真实钉钉排班变化要等 App 同步或系统执行允许的后台刷新后才能检测。
