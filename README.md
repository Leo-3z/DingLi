# 钉历 DingLi

一个原生 SwiftUI 日历与 WidgetKit 桌面小组件 App，面向想要在 iPhone 主屏幕直接查看钉钉日程的用户。最低系统为 iOS 17。

![钉历界面与小组件设计预览](preview.png)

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
- 深链：点击小组件中的具体日程可打开 App 并定位到该日程。
- 后台刷新：`BGAppRefreshTask` 定期拉取，主应用回到前台时也会做节流同步。
- 安全：钉钉 CalDAV 专用密码只存 Keychain；小组件只读取 App Group 里的只读日程快照。

## 钉钉同步方案

当前版本采用两条可落地的移动端链路。

### 1. 钉钉 CalDAV 直连（主方案）

用户在钉钉里生成 CalDAV 专用凭据后填入「同步 → 钉钉日历」：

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

部署说明和接口格式见 [Bridge/README.md](Bridge/README.md)。App 内进入「同步 → 考勤班次 → 配置钉钉排班」，选择「HTTPS 网关」，填写网关 URL、Bearer Token、员工 userId 和操作人 userId。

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

App 的「同步 → 考勤班次」始终提供「识别图片 / 手动编辑班次」入口：

- 使用 `PhotosPicker` 选择排班截图，不需要把图片上传到外部服务。
- 使用 Apple Vision 在本机做简体中文/英文 OCR。
- `ShiftOCRParser` 会尝试识别日期、早班/晚班/夜班/A班、排休、起止时间、次日跨天、午休/休息时段和自定义班次名。
- 识别结果进入可编辑表单，可修改日期、班次名称、排休状态、多卡段、次日结束、休息时段，也可增加或删除任意一天。
- 内置早班、中班、晚班三套可编辑时间模板；既可按照班次名称批量套用到全部日期，也可选择“全部/早班/中班/晚班”一次覆盖多天的统一时段。
- 保存后切换到「图片识别」排班来源，替换相同日期的现有班次，并立即刷新月历、今日页和桌面小组件。
- 日历刷新不会覆盖图片导入的班次；重新配置官方接口或 HTTPS 网关后才会切回网络同步。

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
7. 先在 App 的「同步」页连接钉钉 CalDAV 或授权系统日历，再回到主屏幕添加「钉历 · 日程」小组件。

> 真机最能反映小组件、App Group 与后台刷新的真实行为。CalDAV 测试账号不随工程提供，连接测试需要你自己的钉钉专用凭据。

## 测试

`DingLiTests` Target 不依赖宿主 App，覆盖：

- iCalendar 折行、时区、全天、取消状态、地点、备注、组织者、参与人和会议链接解析。
- `DAILY / WEEKLY / MONTHLY` 重复规则、`COUNT / UNTIL / BYDAY / EXDATE`、单次改期覆盖。
- CalDAV 地址规范化、HTTPS 限制、`multistatus` XML 与 `calendar-multiget` 请求。
- 钉钉排班列表与班次详情归一化、跨天夜班、多卡段、休息时段、排休和网关 JSON。
- 排班截图文字解析：多行/单行日期、班次名、跨天夜班、午休、排休和自定义班次名。

共 18 个核心测试。也可以在 Xcode 中按 `⌘U` 运行整个 `DingLiTests` Target。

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
│   └── DemoData.swift             动态示例日程
├── DingLi/
│   ├── AppModel.swift             同步协调与界面状态
│   ├── AppDelegate.swift          后台刷新注册
│   ├── Views/                     今日、月历、同步设置、OCR 校对与班次编辑
│   └── Services/                  Keychain、EventKit、CalDAV、钉钉排班、Vision OCR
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
