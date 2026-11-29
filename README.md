# Planora

## 交互式演示 / Interactive Demo

[打开 Planora 交互式网页演示 / Open the interactive web demo](https://zhangchengzezcz.github.io/planora/)

[![Planora interactive demo](https://zhangchengzezcz.github.io/planora/og.png)](https://zhangchengzezcz.github.io/planora/)

网页演示覆盖主要手机流程：任务、课程与成绩三种视图、时间表、最近七天出勤、消息、同步演示与撤销、帮助搜索和任务备份。手机使用全屏界面。数据只保存在当前浏览器，同步为示例模拟，不连接学校账号；网页材质不等于 Apple 原生 Liquid Glass，也不用于展示 Mac 最新的原生顶栏。

The browser demo covers the main mobile flows: tasks, courses and three grade views, timetable, last-seven-day attendance, messages, simulated sync/undo, help search and task backups. Mobile uses a full-screen interface. Data stays in this browser; sync is a sample simulation without a school account. Web materials are not native Apple Liquid Glass, and the demo does not represent the latest native Mac toolbar.

## Planora 2.4.6

### 中文

Planora 不是 ManageBac 的替代品。

Planora 帮助 IB 与 IGCSE 学生整理 ManageBac 中分散的课程、任务、截止日期、成绩与出勤信息，并在本机安排自己的学习。完整课程内容与原始记录仍以 ManageBac 为准。

1.7.13 修复保存失败处理与重复任务续排，明确同步状态、时间表清理和出勤统计的范围，并将自动备份迁移到独立文件。Mac 显示切换采用系统玻璃按钮；帮助中心新增日语，保留中英文内容。

**出勤说明：** 首页仅统计最近 7 天已导入的课次，不包含未来课程。出勤详情默认本周，也可选择历史周，仅使用日期范围匹配的学校汇总。未记录不计入分母，迟到计入出勤。未同步的课次无法纳入统计。iPhone 首页没有成绩模式切换，软件更新仅适用于 Mac。

### English

Planora is not a replacement for ManageBac.

Planora helps IB and IGCSE students organize courses, tasks, deadlines, grades, and attendance from ManageBac, then plan their own work locally. ManageBac remains the source for full course content and original records.

Version 1.7.13 fixes failed-save handling and rolling recurrence, clarifies sync authority and timetable/attendance ranges, and moves automatic backups to a separate file. Mac display controls use system glass buttons. The Help Center now supports Japanese alongside Chinese and English.

**Attendance note:** Home covers imported lessons from the last 7 days, excluding future lessons. Details defaults to this week, allows historical weeks and only uses a school overview with a matching range. Unrecorded lessons are excluded; late arrivals count toward attendance. Unsynced lessons cannot be counted. There is no Home grade-mode switch on iPhone. In-app updates are Mac-only.

1.7.14 增加 Mac 横向玻璃控件拖动切换，保留移动端原生控件。

1.7.14 adds horizontal drag selection to Mac glass controls while preserving native mobile controls.

1.7.15 修复 Mac 临时签名包的 Sparkle 启动加载失败。此包未经过 Apple 公证。

1.7.15 fixes Sparkle loading in ad-hoc signed Mac builds. This distribution is not Apple-notarized.

1.7.16 修复同步连接误判，增加导入重试及退出入口，并将个人资料持久化以避免清除偏好后重新进入引导。

1.7.16 fixes false stale-sync rejection, adds import recovery, and persists profiles outside preferences.

1.7.17 新增撤销最近一次导入/同步、清空全部学习数据，以及 Mac 任务页导入入口。个人名称、头像与外观保留。

1.7.17 adds undo for the latest import/sync, a learning-data reset, and an import entry in the Mac task workspace. Your name, avatar and appearance are preserved.

1.8.4 在 macOS 27 使用原生 NSSegmentedControl 的 tabs 角色，点击、横向拖动和玻璃材质转换由系统处理；macOS 26 保留兼容实现。侧栏/新建放在窗口顶栏左侧，通知/头像采用系统工具栏布局；手机与 iPad 界面不变。

1.8.4 uses the native NSSegmentedControl tabs role on macOS 27, letting the system handle clicks, horizontal dragging and glass transitions. macOS 26 retains the compatibility implementation. Sidebar/new-task actions sit on the left; notification/avatar actions use system toolbar layout. iPhone/iPad layouts remain unchanged.

菜单栏采用透明交错任务条图标；截止前 24 小时及逾期任务自动显示高优先级，保留手动设置。任务详情可点击课程跳转。

The menu bar uses a transparent task-bar template icon. Tasks due within 24 hours or overdue display automatic high priority without overwriting manual settings. Course rows in task details open the associated course.

**下载 / Download:** [Planora 2.4.6 for Mac](https://github.com/zhangchengzezcz/planora/releases/tag/2.4.6)

2.4.6 修复 iPhone 和 iPad 的重复玻璃按钮，新增手机端 Planora AI。两端可在设备支持时直接使用 Apple 端侧模型，无需密钥；千问和其他外部模型仍为独立的可选服务。

2.4.6 removes overlapping glass in iPhone and iPad controls and introduces Planora AI on mobile. Both platforms can use the Apple on-device model without a key when the system makes it available. Qwen and other external providers are separate and optional.

2.4.5.1 修复中文输入法 Enter 误发、拆分 Siri AI 与通义千问状态灯、修正「未完成任务」计数与防胡编上下文，并新增必应 / 百度百科 / Google 联网检索。

2.4.5.1 fixes macOS CJK IME Enter handling, separates Apple Siri AI and China Qwen status indicators, fixes Open Tasks accuracy and grounding, and adds Bing, Baidu Baike, and Google search.

2.4.5 修复本机小模型对话复读与注意力锁定，新增 Apple 本地模型（Siri AI / 中国大陆 AI）与 DeepSeek / GPT 等外部模型 API 导入。

2.4.5 fixes local 1B repetition and attention lock-in, adds Apple Foundation Models (Siri AI & China Mainland AI), and adds external model API import (DeepSeek, GPT, Qwen, Kimi, GLM, Ollama, custom).

2.4.4 为学习助手新增可选联网搜索（自动适配代理 + 真实来源引用）与按任务一键查找参考资料。

2.4.4 adds opt-in proxy-aware web search with clickable citations and one-click study resource research for tasks.

2.4.3.1 将「学习助手」与「智能规划」统一整合进三层 Planora AI 工作区，理顺导航层级并优化 macOS 人机交互。

2.4.3.1 unifies Study Assistant and Smart Schedule into a single 3-layer Planora AI workspace with cleaner macOS navigation and ergonomics.

2.4.3 将聊天输入框状态胶囊升级为真实本机 MLX 上下文占用环、流式实时速度与可点击遥测详情。

2.4.3 upgrades the chat composer pill to real live MLX context usage, streaming throughput, and a clickable telemetry popover.

2.4.2 紧急修复升级欢迎页按钮变灰无法点击的问题。

2.4.2 fixes the unresponsive upgrade welcome window hotfix.

2.4.1 修复多轮对话上下文劫持与复读，新增右下角「当前对话」任务上下文模式弹框（纯净对话 / 智能按需 / 始终带任务）。

2.4.1 fixes multi-turn recall-wrapper hijacking and adds the bottom-right "This Conversation" context mode popover (Pure Chat / Smart Context / Always Tasks).

2.4 推出独立三层「学习助手」（支持对话删除、搜索、自动主题命名与本机 Vision OCR 识图/PDF 提字）、多路 TCP 下载加速、预计剩余时间与 Clash/Stash 代理自动适配，并修复菜单栏后台留驻与老用户 1120 × 760 升级欢迎窗。

2.4 introduces a standalone 3-layer Study Assistant (delete/rename/auto-title chats and on-device Vision OCR / PDF text extraction), 8-lane download acceleration with ETA and automatic proxy adaptation, and fixes for Menu Bar residency and the 1120 × 760 returning-user What's New window.

2.3 升级端内 MiniCPM5 v10 模型、全新悬浮聊天输入框，新增日历就地任务详情与 ManageBac 老师说明只读获取，并改进科目映射与任务说明上下文。

2.3 upgrades on-device AI to MiniCPM5 v10, introduces a redesigned floating chat composer, adds in-place calendar task details with read-only ManageBac instructions, and improves subject mapping and bounded task notes in chat.

2.1 增加端内连续对话、顶栏「问问 AI」和本机聊天记录，改进计划预览与科目、截止时间核对。

2.1 adds local multi-turn chat, toolbar Ask AI, saved conversations, and better schedule previews and task draft review.

2.0 加入端内 Planora AI、自动优先级、可续传下载，以及独立的用户协议和隐私政策。模型可在 Mac 的 Planora AI 设置中单独下载。

2.0 adds on-device Planora AI, automatic priority, resumable downloads, and separate User Agreement and Privacy Policy screens. Download the optional model from Planora AI settings on Mac.

1.8.13 修复 Mac 单选任务的编辑入口，并统一首页与任务整页详情的顶栏：消息、头像、图标编辑在右侧共框，置顶独立居中。保留 1.8.12 的整页导航与居中阅读宽度，双击进入详情，不恢复任务副栏。

1.8.13 restores editing for a single selected Mac task and unifies full-page task detail toolbars: Messages, Profile and icon-only Edit share the right-hand native group, with Pin centered separately. Keep 1.8.12 full-page navigation and centered reading width; double-click opens details without an inspector.

1.8.11 修复菜单栏打开任务时窗口闪烁和桌面来回切换。任务页右侧共框显示消息、头像和选中任务的编辑入口，置顶独立居中；移除重复的详情按钮，保留双击打开。

1.8.11 fixes menu-bar task window activation flicker. Selected tasks show Edit alongside notifications and profile in the native right-hand toolbar group, with Pin centered separately. The redundant detail button is removed; double-click details remain available.

1.8.10 紧急修复 1.8.9 Mac 单击任务时的数据库查询崩溃。无需清除或重新导入数据，请直接更新。

1.8.10 fixes the critical task-selection database query crash in 1.8.9 on Mac. Update in place; no data reset or reimport is required.

1.8.9 调整菜单栏打开任务的激活时序，避免在后台提前切换顶栏；显示每项任务的优先级，并为同步时间添加说明。任务检查器置顶按钮独立居中，编辑并入通知/头像组；任务页三个操作按钮使用局部玻璃板，保留其他页面样式。

1.8.9 defers menu-bar routes until the main window is active/key, labels task priority and sync time, centers the inspector pin, groups Edit with notification/profile controls, and gives task workspace actions a local glass surface.

1.8.8 修复菜单栏任务点击反复创建主页的问题，复用单一主窗口并打开对应任务检查器。菜单栏图标去除内部空白、扩大有效轮廓；任务列表增加高优先级旗标与逾期时间强调。

1.8.8 fixes repeated Home windows when selecting menu-bar tasks: the main window is reused and the matching task inspector opens. The template icon fills its canvas, and task rows show high-priority flags and overdue-date emphasis.

1.8.7 移除 Mac 根视图遗留的全局玻璃按钮样式，恢复通知与头像的原生工具栏按钮组和稳定尺寸；修复出勤空状态居中、空任务页筛选栏位置及英文状态文字截断，并收紧文字切换栏的多余留白。

1.8.7 removes the remaining root-level Mac glass button style, restores native notification/profile toolbar grouping and stable sizing, centers the attendance empty state, keeps empty-task filters at the top, and fits complete localized status labels without excessive spacing.

1.8.6 紧急恢复 Mac 普通按钮、选择项与设置的原有材质和颜色，撤回 1.8.4 扩散的玻璃样式。已确认的横向模式切换、顶栏及功能修复保持不变；iPhone/iPad 样式不受此恢复影响。

1.8.6 restores the original Mac button, selection and settings materials/colors, removing the overly broad glass styling introduced in 1.8.4. Approved horizontal mode controls, the toolbar and functional fixes remain unchanged. iPhone/iPad styling is unaffected.

1.8.5 更新首次启动与介绍页，使用当前 Icon Composer 图标的浅深色版本，以冷白、石墨灰和克制的蓝绿配色统一原生 App 与网页演示。已完成引导的用户仍直接进入主页。

1.8.5 refreshes the first-launch welcome and introduction using light/dark renditions of the current Icon Composer artwork. Cool-white, graphite and restrained blue-green accents align the native app and browser demo. Returning users still open Home directly.

1.8.4 统一克制配色的玻璃按钮，菜单栏同步复用主窗口流程，首次关闭可选择后台运行或退出。完整同步可选择是否更新消息与课表，并修复三天课表漏读及跨周混用；任务检查器支持直接打开课程详情。

1.8.4 adds restrained glass actions, routes menu-bar sync through the main window, and lets you choose background mode or quitting on first close. Full sync offers optional message/timetable modules, fixes three-day timetable parsing and mixed-week displays, and supports course links in the task inspector.

## 当前版本 / Current Version

- Version: **2.4.6** (build **59**)
- Platforms: **iOS / iPadOS 26+**, **macOS 26+**
- Built with SwiftUI, SwiftData, and platform-native navigation
- Mac update channel: Sparkle; iPhone and iPad do not use Sparkle
- Mac task interaction: single-click to select, double-click for full-page details; Edit is available for one selected task and in details
- Mac distribution: ad-hoc signed, not Apple-notarized; updating does not require a data reset or reimport

### 1.8 同步与菜单栏 / Sync and Menu Bar

快速同步更新全局任务列表、当前消息页、当周时间表与出勤，不逐课程扫描单元、教师详情及历史消息。
完整同步保留所有读取流程，适用于首次连接、补全历史与核查课程内容。两种方式均合并更新，不因未扫描而删除现有单元。
自动同步仅在前台活动时运行，最多每15分钟一次，每24小时安排完整同步；关闭应用或没有活动窗口时不承诺持续后台网络读取。
Mac 菜单栏使用系统模板图标自动适配明暗颜色；首次关闭主窗口时选择后台运行或退出，可在设置中更改。后台模式隐藏 Dock 图标，菜单栏仍可打开应用、查看待办任务、手动同步。选择“退出 Planora”才完全退出。不自动设置登录启动。

Quick sync refreshes global task lists, the current notification page and this week's timetable/attendance without scanning every course's units, teacher details or message history.
Full sync retains the complete scan for initial connection, history and course verification. Unscanned existing units remain intact.
Automatic sync runs only while active, at most every 15 minutes, with a full refresh every 24 hours. Continuous network activity is not promised while closed or without an active window.
The Mac menu-bar template icon follows system colors. On first close, choose background mode or quitting; change this in Settings. Background mode hides the Dock icon and retains pending tasks, manual sync and reopening through the menu bar. Choose Quit Planora to exit. Login startup is not enabled automatically.

## 功能范围 / Scope

### 中文

- 欢迎动画与 Planora 品牌首屏
- 清楚的 App 介绍页，采用接近 Apple 系统 App 的简洁信息布局
- 用户名录入流程，主页问候语会显示用户输入的名字
- IB / IGCSE 课程体系选择
- 科目与额外学习内容选择
- SwiftData 真实任务创建与保存
- 任务类型选择：Assignment、IA、EE、TOK、CAS、Exam、Event、Custom
- 任务表单：标题、科目、Deadline、计划完成日期、提醒、重复规则、优先级、进度类型、时间线和备注
- 创建表单会根据任务类型预设标题、Deadline、进度类型和阶段，并使用用户已选择的科目
- 进度支持百分比与阶段两种类型
- 任务详情、编辑、完成、重新打开、删除撤销和优先级管理
- iPhone 与 Mac 共用任务置顶、置顶优先排序和 JSON 备份恢复
- IA、EE、TOK、CAS、Practical 与 Revision 学术工作流模板
- 本地多重提醒、推迟提醒与最近 48 条系统通知滚动队列
- 每日、每周、双周、每月与自定义重复任务，并支持本次、本次及以后、整个系列
- 快速新建、今日计划、本周计划与计划完成日期
- 任务搜索、筛选、排序、科目 Dashboard 和应用内月历
- JSON v9 备份、导入预览、重复识别、覆盖策略、事务回滚与自动本地备份
- JSON v9 的 `tasks[].detail` 记录任务说明；`remoteInstructions` 记录 ManageBac 老师原文；`notes` 仍是个人笔记。iPhone、iPad 和 Mac 可用同一文件手动传递这些内容，不会自动跨设备同步。旧备份缺少 `detail` 时，覆盖导入会保留现有说明。
- 主页从 SwiftData 读取真实任务，空状态不再显示假任务
- Learning Progress 只基于真实任务显示，空任务时不展示静态学习进度
- 主页包括 Current Focus、最多两项 Upcoming Tasks、可翻周的 Calendar Preview、成绩、Learning Progress 和出勤
- “我的”页面，包括个人信息、课程、科目、外观、任务显示与备份设置
- iPhone 与 Mac 均支持仅保存在本机的个人头像和姓名缩写头像
- 系统 TabView 底栏：首页、任务、我的、搜索和 prominent 新建
- iPhone 与 iPad 保留系统导航控件；成绩显示模式使用原生 Segmented Control
- 英文、简体中文与日文 String Catalog 完整本地化
- macOS 26+ 原生侧栏工作区，可访问首页、今日、本周、任务、课程、出勤和消息
- Mac 使用侧栏搜索、系统任务表格、整页任务详情与独立设置窗口；单击选择任务，双击进入详情，单选和详情均可编辑
- Mac 个人页支持仅保存在本机的自定义头像，并可随时恢复为姓名缩写
- Mac 支持 `⌘N` 新建任务与 `⌘F` 搜索，隐藏工具栏后可通过系统命令重新显示
- Xcode 文件系统同步目录自动管理源码归属，不再依赖手工维护的 Sources 文件列表
- 共享模型、状态、存储与业务能力；iPhone 与 Mac 仅保留各自轻量、原生的界面壳层
- ManageBac 课程工作区显示教师、Unit 与关联任务，并识别 PDP/PDP1/PDP2、GP/GPTPD 与 Global Perspectives
- 科目与 ManageBac 课程工作区支持 Topic 掌握度、成绩和趋势平均值；成绩可切换数字、柱状图及折线图
- Mac 与 iPad 首页成绩可按时间横向浏览，并可按科目筛选；不同科目使用不同颜色
- ManageBac 同步单独显示出勤项目；课程与时间表入口均可打开出勤明细
- Mac 应用内通过 Sparkle 检查和安装更新；iPhone 与 iPad 不包含该更新器
- Exam 与 Revision 任务支持关联 Topic、考试范围、目标成绩及 Past Paper 目标与完成量
- JSON v9 备份完整保留 Topic、Assessment 与考试复习规划，并支持安全去重、覆盖和新副本导入
- 本地 `LearningProfile.json` 保存学习空间，UserDefaults 保存显示偏好，SwiftData 保存学习数据

### English

- Animated Planora welcome screen
- Clear feature introduction screen inspired by Apple system onboarding patterns
- Username entry flow, with the dashboard greeting using the entered name
- IB / IGCSE curriculum selection
- Subject and extra learning selection
- Real SwiftData task creation and persistence
- Task type selection: Assignment, IA, EE, TOK, CAS, Exam, Event, Custom
- Task forms with title, subject, deadline, planned date, reminders, recurrence, priority, progress, timeline, and notes
- Creation forms use task-type defaults for title, deadline, progress type, and stages, based on the user's selected subjects
- Progress supports both percentage and stage-based tracking
- Task details, editing, completion, reopening, undoable deletion, and priority management
- Shared task pinning, pinned-first ordering, and JSON backup restoration on iPhone and Mac
- Academic workflow templates for IA, EE, TOK, CAS, Practical, and Revision
- Multiple local reminders, snoozing, and a rolling queue of the nearest 48 system notifications
- Daily, weekly, biweekly, monthly, and custom recurring tasks with occurrence, future, and series scopes
- Quick Create, Today planning, This Week planning, and planned completion dates
- Task search, filters, sorting, subject dashboards, and an in-app monthly calendar
- JSON v9 backup with import previews, duplicate detection, overwrite strategies, transactional rollback, and automatic local backups
- Dashboard reads real SwiftData tasks and shows an empty state instead of fake tasks
- Learning Progress is shown only from real tasks, with no static progress when there are no tasks
- Home with Current Focus, up to two Upcoming Tasks, a navigable Calendar Preview, grades, Learning Progress, and attendance
- Profile screen with personal, curriculum, subject, appearance, task-display, and backup settings
- Device-local profile avatars and generated initials on both iPhone and Mac
- System TabView bar with Home, Tasks, Profile, Search, and prominent Create
- System navigation controls on iPhone and iPad, with a native Segmented Control for grade display modes
- Complete String Catalog localization in English, Simplified Chinese, and Japanese
- A native macOS 26+ sidebar workspace for Home, Today, This Week, Tasks, Courses, Attendance, and Messages
- Sidebar search, a native task table, full-page task details, and a dedicated Settings window on Mac; single-click selects, double-click opens details, and both single selection and details support editing
- Mac keyboard shortcuts for New Task (`⌘N`) and Search (`⌘F`), with the system command available to restore a hidden toolbar
- Xcode file-system-synchronized folders manage source membership automatically instead of a manually maintained Sources list
- Shared models, state, storage, and feature logic with lightweight platform-native presentation shells for iPhone and Mac
- A ManageBac course workspace for teachers, units, and related tasks, including PDP/PDP1/PDP2, GP/GPTPD, and Global Perspectives recognition
- Topic mastery, grades, and current averages in subject and ManageBac course workspaces; switch grades between numbers, bars, and lines
- Chronological, horizontally scrolling Home grade bars on Mac and iPad, with subject filtering and distinct subject colors
- A separate attendance item during ManageBac sync, with attendance details reachable from both Courses and Timetable
- Sparkle-based in-app updates on Mac only; iPhone and iPad do not include this updater
- Topic links, exam scope, target score, and Past Paper goals for Exam and Revision tasks
- JSON v9 backup support for topics, assessments, and exam planning with safe skip, overwrite, and import-as-new strategies
- Local `LearningProfile.json` persistence for the learning profile, UserDefaults for display preferences, and SwiftData for learning data

## 项目结构 / Project Structure

```text
planora/
  Components/     Shared SwiftUI components, glass surfaces, and grade charts
  Create/         Task type selection and task creation form
  Dashboard/      Home dashboard and main app tab shell
  Mac/            Native macOS presentation shell and software updater
  ManageBac/      Read-only connection, courses, attendance, and task import
  Models/         App phases, curriculum models, SwiftData task model, subject library
  Onboarding/     Welcome, feature intro, username, curriculum, and subject selection
  Profile/        Profile, subjects, appearance, task display, and backup settings
  Recurrence/     Recurrence rules and series editing
  Reminders/      Local notification scheduling and reminder editing
  Search/         Indexed task search and filtering
  Tasks/          Task details, lists, persistence, backup, and operations
  State/          Observable app store and persistence
  Theme/          Colors, layout constants, navigation helpers
```

## 开发环境 / Development

### 中文

1. 使用 Xcode 打开 `planora.xcodeproj`。
2. 选择 `planora` scheme。
3. 选择 iPhone 模拟器、真机，或 `My Mac` 运行。
4. 命令行构建使用当前 `xcode-select` 选中的 Xcode；如需指定其他 Xcode，再设置 `DEVELOPER_DIR`。

iOS Simulator 无签名构建：

```bash
xcodebuild -project planora.xcodeproj \
  -scheme planora \
  -destination 'generic/platform=iOS Simulator' \
  -configuration Debug \
  build CODE_SIGNING_ALLOWED=NO
```

原生 macOS 构建：

```bash
xcodebuild -project planora.xcodeproj \
  -scheme planora \
  -destination 'platform=macOS,arch=arm64' \
  build CODE_SIGNING_ALLOWED=NO
```

### English

1. Open `planora.xcodeproj` in Xcode.
2. Select the `planora` scheme.
3. Run on an iPhone simulator, device, or `My Mac`.
4. Command-line builds use the Xcode selected by `xcode-select`; set `DEVELOPER_DIR` only when selecting another installation.

Unsigned iOS Simulator build:

```bash
xcodebuild -project planora.xcodeproj \
  -scheme planora \
  -destination 'generic/platform=iOS Simulator' \
  -configuration Debug \
  build CODE_SIGNING_ALLOWED=NO
```

Native macOS build:

```bash
xcodebuild -project planora.xcodeproj \
  -scheme planora \
  -destination 'platform=macOS,arch=arm64' \
  build CODE_SIGNING_ALLOWED=NO
```

## 设计方向 / Design Direction

### 中文

Planora 在 iPhone、iPad 和 Mac 上使用各平台原生导航；任务、课程、成绩与出勤共享模型和同步逻辑，界面按屏幕空间调整。成绩模式使用系统 Segmented Control，Mac 软件更新与窗口布局留在 Mac 专属代码中。玻璃材质用于界面层次，不取代内容的可读性。

### English

Planora uses platform-native navigation on iPhone, iPad, and Mac. Tasks, courses, grades, and attendance share models and sync logic, while layouts adapt to available space. Grade modes use a system Segmented Control; software updates and window layout remain Mac-specific. Glass materials support visual hierarchy without compromising legibility.

## 后续计划 / Next Steps

- 小组件与快捷指令 / Widgets and App Intents
- 无障碍与多窗口体验完善 / Accessibility and multi-window refinement
- 可选的本地学习计时与实际用时分析 / Optional local study timing and actual-duration analysis

## License

Private project. All rights reserved unless a license is added later.

<!-- PLANORA_UNINSTALL_BEGIN -->

## 完整卸载 / Complete Uninstall

### 用户数据与缓存 / User Data vs Cache

Mac 正式版只有一个正在使用的任务数据库：
`~/Library/Application Support/Planora/Planora.store`。
同目录的 `-wal`、`-shm` 是数据库组成部分，不是可清理缓存。
`AutomaticBackup.json`、`LatestImport.json`、`LearningProfile.json` 和 `ProfileAvatar.png` 也是用户数据。
不要让 CleanMyMac 或其他清理工具删除整个 Application Support/Planora。

Only `~/Library/Caches/com.zhangchengze.planora.mac` is disposable app cache.
Database WAL/SHM files, backups and avatars are user data, not cache.
After quitting Planora, you may remove `~/Library/Caches/com.zhangchengze.planora.mac` to clear cache without touching user data.
Third-party cleaners control their own classifications; review their deletion list.

连接记录位于同一用户数据目录的 `ManageBacConnection.json`（不含密码或 Cookie）。
偏好设置位于 `~/Library/Preferences/com.zhangchengze.planora.mac.plist`。
WebKit/HTTPStorages 下的应用专属目录包含学校登录网站数据，删除会要求重新登录，
但不应删除任务。它们不包含在上述清缓存脚本中。

Preferences and website login data are not included in cache cleaning.
Removing website data can require signing in again; it does not remove the task store.

### 撤销导入与清空学习数据 / Import Recovery

Mac 任务页“导入”、课程页更新入口、设置，以及移动端个人资料的备份区域提供恢复操作。
“撤销最近一次导入”恢复到最近一次备份导入或 ManageBac 同步之前的完整学习数据；之后的学习数据编辑也会被替换。
它仅支持 1.7.17 起生成的恢复点，不能回溯升级前的导入。
“清空全部学习数据”删除任务（包括个人任务）、课程、单元、成绩、教师、消息、课表、出勤及应用内部恢复备份。
两种操作均保留个人名称、头像和外观，并断开 ManageBac，防止自动同步重新导入。需要时可重新连接。
清空前请导出备份；应用不会删除你手动导出到外部的文件。

Recovery is available from Mac task import, course updates, Settings and the mobile profile backup area.
Undo restores all learning data to the point before the latest backup import or ManageBac sync, replacing later learning-data edits too.
Recovery points start with 1.7.17; earlier imports cannot be individually undone.
Clear removes all learning records, including personal tasks and internal recovery backups.
Both actions preserve your name, avatar and appearance and disconnect ManageBac to prevent automatic re-import.
Export a backup before clearing. Manually exported external files remain untouched.

旧版 `~/Library/Application Support/default.store` 仅作为迁移来源，迁移成功后不再写入。
为防误删其他应用同名数据库，升级不会自动删除这组旧文件。
确认它属于 Planora 且新库数据完整后，可备份再移走旧库及其 `-wal/-shm`。
桌面上的手动备份与 Vlog 的 `Planora-Vlog` 目录不会由正式版卸载流程删除。

The legacy default.store is a migration source only, not a second active database.
Keep it until ownership and migration are verified; never blindly delete generic default.store files.
Manual backups and the separate Vlog project/data are intentionally preserved.

正常更新通过 Sparkle 替换应用包，不移动或重置上述用户数据，无需 PKG。
无法启动的旧版（例如受签名问题影响的 1.7.14）需手动下载新版并替换应用。
不要先运行下面的完整卸载命令。应用签名修复不等于 Apple 公证。

Sparkle updates replace the app bundle while leaving user data in place.
If an old app cannot launch, manually replace it with the new download; do not run full uninstall first.

### 中文

如果只想卸载 Planora App，将 `/Applications/planora.app` 移到废纸篓即可。

如果希望**完整删除 Planora 以及它在当前 Mac 用户账户中保存的本地数据、偏好设置、缓存、日志、保存状态和 Sparkle 更新数据**，请先退出 Planora，然后在 Terminal 中执行下面的命令。

**注意：完整删除会永久删除本机 Planora 的本地数据。执行前请先导出或备份仍然需要的 Planora 数据。**

```bash
osascript -e 'tell application "planora" to quit' 2>/dev/null || true
sleep 2

rm -rf "/Applications/planora.app"
rm -rf "$HOME/Applications/planora.app"

rm -rf "$HOME/Library/Application Support/Planora"
rm -rf "$HOME/Library/Application Support/com.zhangchengze.planora.mac"

rm -f "$HOME/Library/Preferences/com.zhangchengze.planora.mac.plist"
rm -rf "$HOME/Library/Caches/com.zhangchengze.planora.mac"

rm -rf "$HOME/Library/Saved Application State/com.zhangchengze.planora.mac.savedState"

rm -rf "$HOME/Library/Logs/Planora"
rm -rf "$HOME/Library/Logs/com.zhangchengze.planora.mac"

rm -rf "$HOME/Library/WebKit/com.zhangchengze.planora.mac"
rm -rf "$HOME/Library/HTTPStorages/com.zhangchengze.planora.mac"
rm -rf "$HOME/Library/HTTPStorages/com.zhangchengze.planora.mac.binarycookies"

rm -rf "$HOME/Library/Caches/com.zhangchengze.planora.mac/org.sparkle-project.Sparkle"
rm -rf "$HOME/Library/Application Support/com.zhangchengze.planora.mac/Update"

find "$HOME/Library" -maxdepth 4 \
  \( -iname '*com.zhangchengze.planora.mac*' -o -iname '*planora*' \) \
  -print 2>/dev/null

```

最后的 `find` 命令只会**列出**仍然包含 `Planora` 或 `com.zhangchengze.planora.mac` 名称的项目，不会自动删除这些额外项目。这样可以在删除未知文件之前先进行检查。

如果只需要删除 App，而希望保留任务、设置和其他本地数据，请不要执行完整删除命令，只删除：

```bash
rm -rf "/Applications/planora.app"
```

### English

To remove only the Planora application, move `/Applications/planora.app` to the Trash.

To **completely remove Planora together with local data, preferences, caches, logs, saved application state, and Sparkle update data stored in the current Mac user account**, quit Planora first and run the following commands in Terminal.

**Warning: a complete uninstall permanently removes Planora's local data from this Mac. Export or back up any Planora data you still need before running these commands.**

```bash
osascript -e 'tell application "planora" to quit' 2>/dev/null || true
sleep 2

rm -rf "/Applications/planora.app"
rm -rf "$HOME/Applications/planora.app"

rm -rf "$HOME/Library/Application Support/Planora"
rm -rf "$HOME/Library/Application Support/com.zhangchengze.planora.mac"

rm -f "$HOME/Library/Preferences/com.zhangchengze.planora.mac.plist"
rm -rf "$HOME/Library/Caches/com.zhangchengze.planora.mac"

rm -rf "$HOME/Library/Saved Application State/com.zhangchengze.planora.mac.savedState"

rm -rf "$HOME/Library/Logs/Planora"
rm -rf "$HOME/Library/Logs/com.zhangchengze.planora.mac"

rm -rf "$HOME/Library/WebKit/com.zhangchengze.planora.mac"
rm -rf "$HOME/Library/HTTPStorages/com.zhangchengze.planora.mac"
rm -rf "$HOME/Library/HTTPStorages/com.zhangchengze.planora.mac.binarycookies"

rm -rf "$HOME/Library/Caches/com.zhangchengze.planora.mac/org.sparkle-project.Sparkle"
rm -rf "$HOME/Library/Application Support/com.zhangchengze.planora.mac/Update"

find "$HOME/Library" -maxdepth 4 \
  \( -iname '*com.zhangchengze.planora.mac*' -o -iname '*planora*' \) \
  -print 2>/dev/null

```

The final `find` command only **lists** remaining items whose names contain `Planora` or `com.zhangchengze.planora.mac`; it does not automatically delete those additional items. This allows them to be reviewed before removing anything unexpected.

If you only want to remove the application while keeping tasks, settings, and other local data, do not run the complete-uninstall commands. Remove only:

```bash
rm -rf "/Applications/planora.app"
```

<!-- PLANORA_UNINSTALL_END -->
