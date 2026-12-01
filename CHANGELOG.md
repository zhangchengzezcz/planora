# Changelog / 更新说明

## 2.4.8 - 2026-12-01

- 菜单栏与 Ask AI 浮窗升级无描边曜黑液态玻璃（上方亮黑、下层高透光学玻璃），优化菜单栏底部纯黑时间与退出按钮层次；主应用 AI 页面采用纯粹亮黑表面，聊天页底部三枚按钮统一为胶囊液态玻璃并支持浮窗内一键全屏与独立头像账号菜单。
- 单一 API（如 DeepSeek、通义千问、Kimi、GLM、OpenAI 等）支持直接在聊天页切换不同模型与思考深度，无需重复添加 API Key；新增 Markdown 表格（支持对齐、横向滚动与整表复制）、列表、引用、公式块与可折叠深度思考展示。
- 联网搜索新增智能决策与相关性过滤（支持由模型自主判断是否联网并提炼关键词）；向 AI 附带包含完整截止时间、详情、老师原文与考试范围的任务 JSON。
- 任务详情页新增一键复制或导出 Markdown（`.md`），Mac 与 iOS 任务主页新增多选批量导出 JSON；同步收录学习空间开场引导动画与 iPhone/iPad Metal MLX 内存与分栏适配优化。
- Obsidian Liquid Glass for the macOS menu bar assistant and floating Ask AI panel, paired with a pure glossy obsidian main AI workspace, unified capsule glass controls, a separate avatar account menu, and in-panel fullscreen expansion.
- Switch models and thinking depth in-place on a single imported API profile inside chat; render Markdown tables, lists, blockquotes, formulas, and collapsible thought processes; add model-decided Auto Web Search with relevance filtering and full task JSON context.
- Copy or export single tasks (with deadline, description, teacher instructions, and exam scope) as `.md` from task details, and batch-export multi-selected tasks to `.json` on macOS and iOS alongside the Learning Space entrance experience and iOS Metal MLX hardening.

## 2.4.7 - 2026-11-30

- Mac 菜单栏助手改用无描边玻璃：深色模式上方为近纯黑，底边逐渐透出背景。只显示优先级最高的两项待办，AI 对话仍在独立窗口打开。
- ManageBac 同步补充读取老师原文；消息支持一键标记已读，后续同步不会重置本地已读状态。
- 聊天按模型调整上下文，优化标题、代码及 JSON 显示。可选 DeepSeek V4.1 Flash、V4 Pro 与思考档位。Apple 端侧模式无需密钥，不转用云端。
- 兼容的 iPhone 和 iPad 可下载现有 Planora Mini，查看速度及连接数，并暂停或续传。
- The Mac menu bar assistant uses borderless glass that fades toward the bottom, a near-black upper surface in Dark Mode, and a top-two priority list. Ask AI still opens in its own window.
- ManageBac sync fetches missing teacher instructions. Mark all messages as read locally without having later syncs reset that choice.
- Chat adapts to model context and formats headings, code and JSON. Optional DeepSeek Flash and Pro profiles support thinking controls. Apple on-device mode never falls back to a cloud provider.
- Compatible iPhones and iPads can download the existing Planora Mini model with speed, connection, pause and resume controls.

## 2.4.6 - 2026-11-29

- iPhone 和 iPad 的任务详情与编辑页采用原生工具栏，去除重复的玻璃材质。聊天输入区与发送按钮共用一层玻璃。
- iPhone、iPad 和 Mac 的完整任务页新增独立说明区，任务页和日历都可在 App 内按需读取老师原文。JSON v9 备份新增任务说明字段，兼容旧备份。
- 手机端新增 Planora AI 标签，可在聊天区从左缘右滑查看历史对话。iOS 和 macOS 在系统模型就绪时均可直接使用 Apple 端侧模型，无需密钥；阿里云通义千问和其他外部模型保持独立，端侧不可用时不会自动改走云端。
- Use native iPhone and iPad task toolbars without duplicate glass, and a single glass surface for the mobile chat composer.
- Show task descriptions prominently across iPhone, iPad and Mac. Read teacher instructions inside task details or the calendar, and transfer descriptions in backward-compatible JSON v9 backups.
- Add the Planora AI tab on iOS with a swipe from the left edge to open conversation history. On both platforms, use Apple's on-device model without a key when available. Qwen Cloud and external providers remain separate; there is no automatic cloud fallback.

## 2.4.5.1 - 2026-11-29

- 修复中文输入法按 Enter 上屏英文时误发/截断/残留（改用原生 AppKit 输入法感知编辑器）；彻底拆分 Apple 本地模型（Siri AI）与中国大陆 AI（通义千问）状态灯；胶囊改为「未完成任务」全量精确计数与防胡编可读任务清单；联网搜索新增国内直连必应中国 + 百度百科，以及代理适配 Google 与可选 Google Custom Search。
- Fix macOS CJK IME Enter-to-commit with native AppKit `NSTextView`, cleanly separate Apple Siri AI vs. China Qwen status lights, rename composer counter to accurate **Open Tasks** with strict task grounding, and add Bing China, Baidu Baike, and Google web search sources.

## 2.4.5 - 2026-11-29

- 修复本机 1B 模型对话重复与注意力锁定（启用 Top-P + RepetitionContext 重复惩罚，收紧历史与任务注入）；接入 **Apple 本地模型（Siri AI / Foundation Models）** 与 **Apple 中国大陆 AI**（按最新 macOS 26/27 SDK 实现），并新增 **DeepSeek / OpenAI GPT / 通义千问 / Kimi / 智谱 GLM / Ollama / 自定义 OpenAI 兼容 API 导入** 与聊天框一键切换。
- Fix local 1B repetition/attention lock-in (Top-P + `RepetitionContext` + focused context), add **Apple Foundation Models (Siri AI & China Mainland AI)** aligned with latest macOS 26/27 SDK, and add **DeepSeek / GPT / Qwen / Kimi / GLM / Ollama / Custom OpenAI-compatible API import** with 1-click composer switching.

## 2.4.4 - 2026-11-29

- 为学习助手新增可选 **联网搜索**（默认关闭，自动适配系统与 Clash / Stash 代理，内置 Wikipedia / DuckDuckGo / OpenAlex 并支持可选 Tavily / Brave 密钥，回复附带可点击真实参考来源）。
- 新增 **按任务一键查找参考资料**（任务详情、任务列表右键及 Planora AI 内快捷入口），仅发送脱敏后的科目与主题，不修改任务笔记。
- Add opt-in proxy-aware **Web Search** (with real clickable source pills and optional Tavily/Brave keys) and **Task Study Resource Finder** across Task Details, Tasks context menu, and Planora AI.

## 2.4.3.1 - 2026-11-29

- 重整 Planora AI 信息架构：将「学习助手」与「智能规划」统一收归左侧栏唯一的 **Planora AI** 三层工作区，移除重复入口与冗余顶部切换器，精简对话栏交互并改为悬停 `•••` / 右键菜单操作。
- Unify Study Assistant and Smart Schedule inside the single **Planora AI** 3-layer workspace, removing duplicate sidebar/tab navigation and refining macOS sidebar and header ergonomics.

## 2.4.3 - 2026-11-29

- 将聊天输入框状态胶囊的静态圆环与旧速率替换为 100% 真实的本机 MLX 上下文占用进度环、流式实时 `tok/s`（过滤后台优先级扫描干扰），并支持点击展开完整推理遥测详情。
- Replace the static composer telemetry ring with real 4,096-token context window usage, live streaming chat `tok/s` (isolated from background priority scans), and a clickable MLX telemetry details popover.

## 2.4.2 - 2026-11-29

- 紧急修复 2.4 / 2.4.1 升级欢迎页因透明宿主窗口抢占焦点并拦截点击导致「同意并继续」变灰无响应的问题。
- Hotfix an unresponsive upgrade welcome window in 2.4 / 2.4.1 where the hidden SwiftUI host window stole key focus and intercepted clicks.

## 2.4.1 - 2026-11-29

- 修复普通多轮对话被回忆包装劫持导致复读的问题；输入框右下角新增「当前对话」上下文模式弹框（纯净对话 / 智能按需[默认] / 始终带任务，支持 `/tasks`），无任务时切换精简通用对话提示词。
- Fix multi-turn recall-wrapper attention hijacking; add the "This Conversation" task-context popover (Pure Chat / Smart Context [Default] / Always Tasks, with `/tasks` trigger) and a cleaner general-chat prompt when no task JSON is attached.

## 2.4 - 2026-11-29

- 新增下载预计剩余时间 (ETA)、8 路独立 TCP 分段加速与系统/Clash/Stash 代理自动适配；严格按语义版本号检查新旧模型。
- 独立「学习助手」页面采用应用内三层设计（原左侧栏不动 + 右侧可折叠聊天列表），支持删除/重命名对话及按聊天内容自动命名；输入框「+」号接入本机 Apple Vision OCR 识图、剪贴板识图与 PDF/文本提取。
- 修复菜单栏后台留驻与重开主窗口/小窗焦点问题，修复 1120 × 760 横向固定启动欢迎窗并确保老用户升级时正确弹出新功能提示。
- Add smoothed download ETA, 8-lane TCP range acceleration, automatic system/Clash/Stash proxy detection, and semantic model version checks.
- Launch standalone 3-layer Study Assistant with conversation search, delete, rename, auto-generated topic titles, and on-device Apple Vision OCR / PDF text extraction on the composer `+` button.
- Fix Menu Bar background residency & window reopening, and fix the 1120 × 760 fixed horizontal welcome & What's New window for returning users.

## 2.3 - 2026-11-29

- 升级端内模型至 MiniCPM5 v10，重构悬浮聊天输入框（含模型切换与实时速度），新增日历就地任务详情与 ManageBac 老师说明只读读取，并优化科目映射与顶栏布局。
- Upgrade on-device AI to MiniCPM5 v10, redesign the floating chat composer with live throughput and model switching, add in-place calendar task details with read-only ManageBac teacher instructions, and refine subject mapping and the Mac toolbar.

## 2.2 - 2026-11-29

- 恢复 Mac 菜单栏常驻项并加入独立的「问问 AI」小窗。支持升级到端内 MiniCPM5 v7，并在模型和软件更新下载中显示实时速度。
- Restore the persistent menu bar item with a separate Ask AI window. Upgrade to MiniCPM5 v7 and view live model and app download speed.

## 2.1 - 2026-11-28

- Mac 学习助手支持本地连续聊天、历史记录和自动上下文压缩。新增顶栏「问问 AI」、分步计划预览、科目与截止时间核对，以及「设置 → 账户」中的两份协议。
- Mac Study Assistant now supports on-device multi-turn chat, saved conversations, and context compaction. Adds toolbar Ask AI, schedule previews, subject and deadline review, and access to both agreements in Settings → Account.

## 2.0 - 2026-11-28

- 端内 Planora AI、自动优先级、模型与 App 更新共用可续传下载设置。首次启动在固定比例窗口显示功能说明，底部独立展示用户协议和隐私政策。
- On-device Planora AI, automatic priority, and shared resumable download settings for models and compatible app updates. First launch includes separate User Agreement and Privacy Policy links.

## 1.7.4 - 2026-09-15

### 中文

- 修复 iOS / iPadOS 26 首页 List 白底、错误跳转箭头、标题挤压和内容边距问题。
- 优化 iPad 首页周历响应式布局。
- 增加 iPhone / iPad 的 iOS 26 首页兼容性回归测试，同时保留 iOS / iPadOS 27 原有界面逻辑。
- 重新验证 ManageBac 新用户连接和任务导入，当前导入正常。
- ManageBac 导入继续使用重复安全的数据处理方式。
- Mac 保持现有 SwiftData 数据、迁移、DMG 和签名更新机制。
- Vendor 继续使用仅 Mac 的 Sparkle 2.9.6。
- DMG 保持内嵌中英文安装背景，并包含独立的 `INSTALLATION.txt`。
- 已知问题：移动端点击主页周历中的日期或周区域可能导致界面卡住并崩溃。

### English

- Fixed iOS / iPadOS 26 Home List white backgrounds, incorrect disclosure arrows, compressed headings, and content margins.
- Improved the responsive iPad Home weekly calendar layout.
- Added iPhone / iPad iOS 26 Home compatibility regression coverage while preserving the existing iOS / iPadOS 27 interface.
- Re-verified first-time ManageBac connection and task import successfully.
- ManageBac import continues to use duplicate-safe data handling.
- Mac retains its existing SwiftData storage, migration, DMG, and signed-update workflow.
- Vendor continues to use Mac-only Sparkle 2.9.6.
- The DMG retains its embedded bilingual installation background and standalone `INSTALLATION.txt`.
- Known issue: tapping a date or week area in the mobile Home weekly calendar may cause the interface to become unresponsive and crash.

## 1.7.3 - 2026-09-14

- 修复 ManageBac 重复键导入崩溃，改用数据库实时索引，保留已有数据。
- 显式数据路径与无损旧库迁移，主窗口和设置共用容器。
- Mac 通知/头像分组与周历自适应布局调整。
- Duplicate-safe imports, consistent legacy-store migration and shared persistence; Mac toolbar and calendar layout fixes.
- 提供签名更新 ZIP 及内嵌中英文安装背景的 DMG；macOS 26 实机和在线安装由用户继续验收。

## 1.7.2 - 2026-09-13

- Mac 软件更新：签名清单与归档、手动及自动检查、可选自动下载；iPhone 不包含更新框架。
- 首页增加可切周的日历预览，保留月历；精简重点/即将到来及成绩区域。
- 修复 ManageBac Completed 分组中未评分任务的完成状态。
- 新增 DMG 安装示意背景、中英文安装说明及签名发布脚本。
- 首个含更新器的版本需要手动安装；本版未经 Apple Developer ID 公证。
- Mac updater with signed feeds and archives; independent iPhone builds; weekly calendar and completion fixes.

## 1.7.1 - 2026-09-12

### 中文

- 首页即将到来的任务限制为两项，Mac 与 iPhone 的日历预览统一置于成绩区域上方。
- Mac 消息与头像移至右上工具栏常显，侧栏与新建组合移至侧栏上方；首页使用完整内容宽度，并增强深浅模式面板边界。
- 侧栏与新建组合使用原生标题栏附件定位到窗口三色按钮旁，避免被详情栏工具栏布局推向右侧。
- 保留现有页面布局，恢复学习概览的彩色玻璃层次，强化课程切换、任务状态和搜索筛选的选中效果。
- Mac 任务状态采用蓝、绿、琥珀和粉色玻璃胶囊，保留拖动切换和键盘操作。
- 修复任务详情的归档按钮显示为方块，改为单层原生玻璃胶囊。
- ManageBac 有效成绩作为任务完成依据，保留暂时漏读的成绩并优先采用课程页结果。
- 同步失败可重试或跳过当前项目，保留已有数据并记录跳过项目；补充 Mac WebKit 调度、超时和进程退出恢复处理。
- macOS 26 的实际同步表现仍需在该系统上验证。

### English

- Limit upcoming tasks to two and place the calendar preview above results on both Mac and iPhone.
- Keep messages and profile in the top-right Mac toolbar, move sidebar/create controls above the sidebar, and use the full home content width with clearer light/dark panel boundaries.
- Anchor sidebar/create controls beside the window traffic lights with a native titlebar accessory instead of the detail-column toolbar.
- Restore tinted glass hierarchy without changing page layout, including learning insights, curriculum selection, task status and search filters.
- Use distinct blue, green, amber and pink Mac status capsules with drag and keyboard interaction.
- Fix the archive action's rectangular appearance with a single native glass capsule.
- Treat valid ManageBac assessments as completion evidence, preserve temporarily missing results and prefer course-page grades.
- Add per-item retry/skip, retained-data safeguards, skipped-item reporting and bounded Mac WebKit scheduling and recovery.
- Actual synchronization on macOS 26 still requires validation on that OS.

## 1.6.7 - 2026-09-03

### 中文

- 适配 ManageBac 2026 年 8 月更新后的 Unit Grid 与独立任务/Unit 页面，新增 `unit-planners`、`unit-plans` 和 `tasks-and-units` 等新版路径识别。
- 将逐门课程的 WebView 页面跳转改为同源只读并发读取，教师与 Unit 元数据不再阻塞任务和截止日期同步。
- 每门课程读取加入独立的 8 秒超时与失败隔离；单门课程结构变化时继续同步其他课程，不再长期卡在“读取教师与 Unit”。
- 页面导航加入 20 秒看门狗，任务列表或首页加载异常时会安全跳过可选数据或明确失败，不再无限等待。
- 新增新版 Unit Grid 的离线 WebKit 回归测试，并通过全部 70 项 iPhone 测试以及 macOS Debug、macOS Release 与 iOS Release 构建。

### English

- Adapted ManageBac import to the August 2026 Unit Grid and separated task/unit pages, including the new `unit-planners`, `unit-plans`, and `tasks-and-units` route patterns.
- Replaced serial WebView course navigation with concurrent same-origin, read-only requests so optional teacher and unit metadata can no longer block task and deadline synchronization.
- Added an independent eight-second timeout and failure isolation per course; a changed course page now lets the remaining courses continue instead of stalling at Read Teachers and Units.
- Added a 20-second navigation watchdog so task-list or workspace loading failures safely advance, skip optional data, or report an error instead of waiting forever.
- Added an offline WebKit regression test for the redesigned Unit Grid and passed all 70 iPhone tests plus macOS Debug, macOS Release, and iOS Release builds.

## 1.6.6 - 2026-09-02

### 中文

- 修复 Mac 侧栏置顶任务查询引用 SwiftData 计算属性导致的启动崩溃，查询现在只使用持久化字段，并兼容现有本地数据库。
- 修复 Xcode 27 对任务备份快照的主线程隔离诊断，子任务与资料链接继续完整写入 JSON v9。
- 清理 String Catalog 中 4 个失效条目，不再显示“源代码中找不到引用”警告，同时保留全部有效的英文、简体中文与日文翻译。
- 新增置顶任务持久化查询回归覆盖，并使用现有磁盘数据库完成 Mac 启动验证。

### English

- Fixed a Mac launch crash caused by querying computed SwiftData archive/deletion properties; the pinned-task query now uses persisted fields and remains compatible with the existing local store.
- Fixed Xcode 27 main-actor diagnostics in task backup snapshots while preserving subtasks and resource links in JSON v9.
- Removed four stale String Catalog entries so Xcode no longer reports missing source references, while retaining every active English, Simplified Chinese, and Japanese translation.
- Expanded the pinned-task persistence regression test and verified Mac launch against the existing on-disk store.

## 1.6.5 - 2026-09-01

### 中文

- 新增课程 Topic 模型与掌握度管理，可在科目及 ManageBac 课程工作区新增、编辑、删除并查看进度。
- 新增 Assessment 成绩记录，支持测验、作业、实验报告、Mock 与 Exam 类型，并显示当前平均成绩。
- Exam 与 Revision 任务新增 Topic 关联、考试范围、目标成绩和 Past Paper 目标/完成量。
- 扩展 JSON v9 备份与导入：完整保留 Topic、Assessment 和考试规划字段，导入新副本时会正确重映射关联 ID。
- 自动备份与导入回滚现在同时保护课程、Unit、Topic、Assessment 和任务，避免失败后留下半成品数据。
- Apple 端完成英文、简体中文与日文 String Catalog 校验；Android 本地工程同步完成 Room 5 迁移与中英文本地化。
- 通过 iPhone 17 Pro、macOS 及 Android 的编译、单元测试、Lint 和 APK 构建验证。

### English

- Added syllabus topics and mastery tracking across subject and ManageBac course workspaces, including create, edit, and delete workflows.
- Added assessment tracking for quizzes, assignments, lab reports, mocks, and exams with current-average feedback.
- Added topic links, exam scope, target scores, and Past Paper goals/completion to Exam and Revision tasks.
- Extended JSON v9 backup and import to preserve topics, assessments, and exam-planning fields, with relationship remapping for import-as-new.
- Automatic backups and transactional rollback now protect courses, units, topics, assessments, and tasks together.
- Validated the Apple String Catalog in English, Simplified Chinese, and Japanese; aligned the local Android project with Room schema 5 and Chinese/English resources.
- Passed iPhone 17 Pro, macOS, and Android compilation, unit-test, lint, and APK build checks.

## 1.6.4 - 2026-08-27

### 中文

- 将本地个人头像迁移到共享组件，iPhone“我的”页面现在也可选择头像或恢复姓名缩写，头像仍仅保存在本机。
- iPhone 任务列表与详情页新增置顶和取消置顶；置顶任务在列表、搜索、科目与首页排序中优先显示。
- JSON v9 备份现在保留任务置顶状态，重复导入和现有备份行为保持不变。
- 优化 iPhone ManageBac 连接卡片，明确并排显示“立即同步”和红色“断开连接”。
- iPhone ManageBac 同步完成后在顶部直接显示“完成”，无需通过关闭操作退出。
- 统一 iPhone 首页与任务页的无任务状态为居中布局。
- iPhone 17 Pro 完整执行 66 项测试，macOS 27 Release 构建通过。

### English

- Moved the local profile avatar into a shared component so iPhone can choose an avatar or return to initials; the image remains device-only.
- Added Pin and Unpin actions to the iPhone task list and detail view, with pinned tasks leading shared list, search, subject, and dashboard ordering.
- JSON v9 backups now preserve task pin state without changing duplicate-import behavior.
- Refined the iPhone ManageBac connection card with clearly visible Sync Now and destructive Disconnect actions side by side.
- Added an immediate Done action to the iPhone ManageBac completion header.
- Centered the empty states on iPhone Home and Tasks.
- Passed all 66 iPhone 17 Pro tests and the macOS 27 Release build.

## 1.6.3 - 2026-08-27

### 中文

- 修复 ManageBac 同步完成页的操作位置：完成后右下角以“完成”替换“取消”，无需滚动即可退出。
- 为课程页打开的 ManageBac 面板补充始终可见的关闭入口，并移除 Mac 表单外围多余的嵌套背景。
- 优化 ManageBac 登录检测：页面提交与完成加载时都会进行短时重试，已登录学生页面可以更快进入只读同步。
- 顶部侧栏与新建入口改用系统导航工具组，消除重复绘制的玻璃层，并避免与返回按钮冲突。
- 任务状态改为单一原生分段控件，同时保留按住拖动切换 Active、Completed 与 Archived 的交互。
- 清理 Mac 个人页的多层 GroupBox/Form 嵌套，并加入仅保存在本机的头像选择与恢复姓名缩写功能。
- 居中首页无任务状态；Mac 内容区继续使用系统纯色背景，并移除无效的背景选择设置。
- 提醒同步改用独立值快照，不再让异步通知任务持有可能被 SwiftData 销毁的模型对象。
- 补齐 String Catalog 中全部有效条目的英文、简体中文与日文翻译。

### English

- Fixed the ManageBac completion action: Done now replaces Cancel at the bottom-right as soon as sync finishes, without requiring scrolling.
- Added a persistent close action for the ManageBac panel opened from Courses and removed the redundant outer Mac form surface.
- Improved ManageBac sign-in detection with short probes at navigation commit and completion so authenticated student pages enter read-only sync sooner.
- Replaced the custom layered toolbar glass with a system navigation control group for Sidebar and New Task, avoiding back-button conflicts.
- Replaced separate task-status buttons with one native segmented control while preserving press-and-drag switching across Active, Completed, and Archived.
- Removed nested GroupBox/Form surfaces from the Mac profile and added a local-only avatar picker with a return-to-initials option.
- Centered the empty Home state, retained the solid system content background, and removed the ineffective Mac background selector.
- Moved reminder synchronization to independent value snapshots so asynchronous notification work no longer retains SwiftData models that may be invalidated.
- Completed English, Simplified Chinese, and Japanese translations for every active String Catalog entry.

## 1.6.2 - 2026-08-27

### 中文

- 将侧栏显示与新建任务融合为工具栏左侧的单一 Liquid Glass 胶囊，减少 Mac 上最常用操作之间的移动距离。
- 侧栏搜索改为 Planora 标题下方常驻的原生搜索框，不再通过额外的搜索与关闭按钮切换。
- 新增侧栏底部账户区、本地头像、个人资料入口、设置入口与帮助占位；用户名在日常界面中保持可见。
- 新增原生 Mac 个人资料页，并扩充独立设置窗口，加入外观、任务显示、备份导入导出与 ManageBac 设置。
- 首页内容在宽窗口中居中排布，减少右侧空旷感。
- 任务状态筛选改用 macOS 27 系统 Liquid Glass 按钮，并支持点击或拖动切换；仅当前状态保留蓝色强调。
- 将 App 与测试目录转换为 Xcode 文件系统同步组；新增源码会自动参与对应 target 构建，不再维护容易遗漏的显式 Sources 清单。
- 保持一套共享模型、状态、存储与业务能力，同时用编译条件隔离 Mac 原生侧栏、表格、检查器和设置壳层，避免把 Mac 界面带入 iPhone 可执行文件。
- 补齐英文、简体中文与日文本地化，并保持 iPhone 现有界面与功能不变。

### English

- Fused the sidebar and New Task controls into a single Liquid Glass capsule at the leading edge of the Mac toolbar, reducing travel between the most common actions.
- Made the native sidebar search field persist below the Planora heading instead of using separate search and close controls.
- Added a sidebar account footer with a local avatar, profile entry, Settings entry, and Help placeholder so the username remains visible during daily use.
- Added a native Mac profile workspace and expanded the dedicated Settings window with appearance, task display, backup, and ManageBac controls.
- Centered the Home content in wide detail windows to improve visual balance.
- Replaced the task status segmented picker with macOS 27 system Liquid Glass buttons that support click and drag selection, with blue emphasis reserved for the active status.
- Converted the app and test directories to Xcode file-system-synchronized groups, so new sources join their target automatically without a fragile explicit Sources list.
- Kept one shared model, state, storage, and feature core while conditionally isolating the native Mac sidebar, table, inspector, and Settings shell from the iPhone executable.
- Completed English, Simplified Chinese, and Japanese localization while preserving the existing iPhone interface and behavior.

## 1.6.1 - 2026-08-27

### 中文

- 完成 Mac 侧栏的第二阶段：加入清晰的 Planora 标题和右侧搜索按钮；原生 Mac 搜索框按需展开，同时保持系统直边侧栏。
- 新增置顶任务区域，最多展示 7 个未完成且未归档的置顶任务，点击后直接打开任务工作区并选中任务。
- Mac 任务表格右键菜单和任务 Inspector 支持置顶与取消置顶；完成或归档后自动从侧栏隐藏。
- 置顶任务使用受限 SwiftData 查询，不为侧栏重复载入全部任务。
- 新增置顶查询测试，并补齐英文、简体中文与日文本地化。

### English

- Completed the second Mac sidebar pass with a clear Planora heading and trailing search button; the native Mac search field expands on demand while preserving the straight-edged system sidebar.
- Added a Pinned Tasks section with up to seven active shortcuts that open and select tasks directly in the task workspace.
- Added Pin and Unpin actions to the Mac task table context menu and task inspector; completed or archived tasks leave the sidebar automatically.
- Used a constrained SwiftData query so the sidebar doesn't load the complete task collection again.
- Added pinned-query coverage and completed English, Simplified Chinese, and Japanese localization.

## 1.6.0 - 2026-08-27

### 中文

- 将 Mac 版本从 Mac Catalyst 重构为原生 macOS 27 App，同时保持 iPhone 现有界面与功能不变。
- 使用系统 `NavigationSplitView` 构建直边侧栏；系统搜索固定在侧栏顶部，首页、任务、课程与 ManageBac 作为紧凑主入口，今日与本周归入规划分组。
- 侧栏图标统一为简约的单色 SF Symbols，不修改应用图标。
- 使用系统工具栏搜索、新建按钮、任务 `Table`、详情 Inspector、`Form` 和独立 Settings 场景，减少自定义装饰与桌面端复古感。
- 加入系统 `ToolbarCommands`，隐藏工具栏后可以从“显示”菜单重新显示。
- 新增 Mac 首页摘要、今日与本周列表、任务筛选与编辑、课程教师、Unit 和关联任务工作区。
- Mac 课程页改为主侧栏加单一内容区，点击课程后在原位进入详情，避免三重栏位长期堆叠。
- 教师姓名与邮箱分开显示：列表只展示姓名，详情将邮箱作为可选择的次级信息。
- ManageBac 课程识别支持 PDP、PDP1、PDP2、GP、GPTPD 和 Global Perspectives，并改进课程名称标准化。
- ManageBac 自动同步完成或失败后立即释放隐藏 WebKit 会话，降低后台资源占用。
- ManageBac 连接页改为原生分步清单与完成摘要；已有课程会在本地重新规范名称，并清理重复教师记录，不会修改学校端数据。
- Mac 首页、任务和课程统计改为单次快照与预计算，减少重复筛选和排序。
- 补齐原生 Mac 工作区新增文本的英文、简体中文和日文本地化。

### English

- Rebuilt the Mac app as a native macOS 27 application instead of Mac Catalyst while preserving the existing iPhone UI and behavior.
- Added a straight-edged system `NavigationSplitView` sidebar with sticky sidebar search, compact Home, Tasks, Courses, and ManageBac destinations, plus a Planning group for Today and This Week.
- Standardized sidebar artwork on restrained monochrome SF Symbols without changing the app icon.
- Adopted system toolbar search, New Task controls, a task `Table`, an Inspector, grouped forms, and a dedicated Settings scene.
- Added `ToolbarCommands` so a hidden toolbar can always be restored from the View menu.
- Added native Mac home summaries, Today and Week lists, task filtering and editing, plus a course workspace for teachers, units, and related tasks.
- Reworked Mac Courses into a sidebar plus one content area, navigating to details in place instead of keeping three permanent columns.
- Separated teacher names from email addresses; course lists show names while details present selectable email as secondary information.
- Extended ManageBac course recognition for PDP, PDP1, PDP2, GP, GPTPD, and Global Perspectives with improved normalization.
- Released the hidden ManageBac WebKit session immediately after automatic sync completes or fails to reduce background resource use.
- Reworked ManageBac connection into a native step checklist with a completion summary; existing local courses are renormalized and duplicate teacher entries are removed without modifying school data.
- Reworked Mac home, task, and course summaries around single-pass snapshots and precomputed counts.
- Completed English, Simplified Chinese, and Japanese localization for the new native Mac workspace.

## 1.5.0 - 2026-08-26

### 中文

- 新增 Mac Catalyst 桌面版本基础，不再将 iPhone Tab 界面直接放大到 Mac。
- Mac 使用系统 `NavigationSplitView` 侧栏，可直接进入首页、今日、本周、任务、搜索、ManageBac 课程和设置。
- Mac 新建任务使用独立桌面面板，并支持 `⌘N` 新建与 `⌘F` 搜索。
- 补齐 String Catalog 中遗漏的格式化条目和 Mac 导航文本。
- 修复英文 ManageBac 任务数量显示内部本地化键名的问题，并补齐 Unit / Units 与 Competitions 的中日文翻译。
- 今日与本周页面改为一次性任务快照，避免大量任务下反复扫描和排序。
- 搜索预先建立标准化字段索引，减少多关键词搜索中的重复字符串处理。
- 任务列表在显示全部任务时跳过无意义的过滤复制，减少大任务集下的内存开销。
- iPhone 继续使用现有系统 TabView 与完整交互，不受桌面布局影响。

### English

- Added the Mac Catalyst desktop foundation instead of scaling the iPhone tab interface onto Mac.
- Added a system `NavigationSplitView` sidebar for Home, Today, This Week, Tasks, Search, ManageBac Courses, and Settings.
- Added a desktop task-creation sheet plus `⌘N` for New Task and `⌘F` for Search.
- Completed previously missing formatted strings and Mac navigation entries in the String Catalog.
- Fixed the English ManageBac task count showing an internal localization key and completed Japanese and Chinese translations for Unit / Units and Competitions.
- Reworked Today and This Week around single-pass snapshots to avoid repeated scans and sorting with large task sets.
- Added normalized search-field indexing to reduce repeated string processing for multi-token queries.
- Avoided unnecessary task-list filtering when all tasks are visible, reducing memory work with large task sets.
- Preserved the existing system TabView and full interaction model on iPhone.

## 1.4.4 - 2026-07-23

### 中文

- 恢复搜索页原有的单排横向筛选栏，不再使用多行网格布局。
- 横向滚动区域延伸到屏幕边缘，筛选控件可以自然滚出屏幕，不再被正文左右边距裁切。
- 首尾滚动位置保留页面安全留白，筛选样式、菜单与搜索行为保持不变。

### English

- Restored the original single-row horizontal filter strip on Search instead of the multi-row grid.
- Extended the horizontal viewport to the screen edges so filters scroll naturally off-screen without being clipped by page margins.
- Preserved safe leading and trailing insets along with all existing filter menus and search behavior.

## 1.4.3 - 2026-07-22

### 中文

- 修复搜索页筛选控件在窄屏左右两侧被裁切的问题。
- 将筛选控件改为自适应网格布局，完整显示科目、任务类型、截止日期、状态与优先级。
- 保留原有搜索、筛选和清除筛选逻辑，不改变任务数据与搜索结果行为。

### English

- Fixed search filter controls being clipped at the left and right edges on narrow screens.
- Replaced the filter strip with an adaptive grid that fully displays Subject, Task Type, Deadline, Status, and Priority.
- Preserved all existing search, filtering, and clear-filter behavior without changing task data or result semantics.

## 1.4.2 - 2026-07-20

### 中文

- 移除实验性的字体自定义功能，所有界面统一恢复 SwiftUI 系统字体。
- 删除字体扫描、字形检测、字体偏好、预览、警告和相关本地化资源，减少运行时代码与资源占用。
- 将各页面字体调用恢复为系统原生修饰器，同时保留原有字号、字重和信息层级。
- 颜色主题、显示模式、背景、任务显示与全部核心任务功能保持不变。
- 将全项目旧式双语 `L(...)` / `LF(...)` 调用迁移到 Swift `String(localized:)` 与 String Catalog。
- 完成 390 个界面 key 的英文、简体中文与日文翻译；Xcode 本地化导出不再报告非字面 key 或缺失源码引用。
- 移除“当前科目”下重复的“编辑科目”入口，保留“我的科目”作为唯一科目管理入口。
- 优化首页、任务页和搜索在 1,000 至 2,000 项任务下的渲染与查询性能。
- 修复大任务集下搜索崩溃、切回首页卡顿和持续输入状态问题。
- 任务列表移除多余披露箭头，任务页与“我的”页采用 iOS 27 系统顶部滚动边缘效果。
- 将项目目标收敛为 iOS，并清理无效 App Intents 元数据警告。

### English

- Removed the experimental custom-font feature and restored the SwiftUI system font throughout the app.
- Removed font discovery, glyph inspection, preferences, previews, warnings, and related localization resources to reduce runtime and resource overhead.
- Restored native system font modifiers while preserving existing sizes, weights, and information hierarchy.
- Color themes, display modes, backgrounds, task-display preferences, and all core task features remain unchanged.
- Migrated all legacy bilingual `L(...)` / `LF(...)` calls to Swift `String(localized:)` and String Catalog.
- Completed English, Simplified Chinese, and Japanese translations for all 390 interface keys; Xcode localization export no longer reports non-literal keys or missing source references.
- Removed the duplicate Edit Subjects action from Current Subjects and kept My Subjects as the single subject-management entry.
- Optimized Home, Tasks, and Search rendering and queries for task sets ranging from 1,000 to 2,000 items.
- Fixed search crashes, delayed Home transitions, and lingering input state with large imported task sets.
- Removed unnecessary disclosure arrows and adopted iOS 27 system top scroll-edge effects in Tasks and Profile.
- Restricted the app target to iOS and removed invalid App Intents metadata warnings.

## 1.4.1 - 2026-07-11

### 中文

- 新增独立单元测试目标，覆盖月末、闰日、夏令时、跨时区、双周、多阶段与滚动提醒队列。
- 修复每月 31 日在短月份跳过实例的问题，并正确处理 2 月 29 日的年度间隔。
- 修复“本次及以后”未真正拆分重复系列的问题，同时保留已完成历史实例。
- 为删除的单次重复实例保存排除日期，避免滚动维护重新生成；撤销删除会同步移除排除记录。
- 修复“删除本次及以后”后无限系列重新生成的问题；删除会截断系列，撤销会恢复原重复规则。
- Deadline 与 Planned Date 新增稳定日历日期标识，切换时区后仍保持原日期。
- 通知重排统一使用最近 48 条滚动队列，并在新建系列、系列编辑、导入和撤销后立即刷新。
- App 激活时会刷新通知权限；普通队列重排会保留有效的推迟提醒，同时清理已完成任务的旧请求。
- 导入保存失败时回滚整个上下文，避免留下半成品。
- 备份格式使用版本 8；未上架阶段只接受当前格式，不再保留 v1、v2、v3 与 v7 兼容解码。
- 加入 2,000 项任务的 SwiftData、查询与备份性能基准。
- 修复重复任务在 UUID 或系列 ID 变化后再次导入的问题；去重会按重复实例的标题、科目、类型与发生日期识别，同时保留同系列不同日期的任务。
- 导入预览现在也会统计同一备份文件内部的重复实例，选择“跳过重复”时只导入一份。
- 合并“作业”与“课程作业”，IGCSE 创建入口不再重复显示课程作业；作业改用原课程作业图标。
- 修复空周仍显示“最忙”日期的问题；只有存在已安排任务时才计算最忙日。
- 今日与本周的“无安排”状态移除玻璃卡片，改为直接嵌入背景的轻量文字。
- 今日空状态只保留“今天没有安排”，移除计划日期操作说明。
- 设置页新增外观自定义，可选择跟随系统、浅色或深色模式。
- 新增极光、天空、薄荷与玫瑰背景，并支持蓝色、绿色、琥珀与粉色强调色；选择会在设备本地保存并即时应用。
- 新增一键恢复默认外观。
- 恢复独立“设置”入口，并将外观与任务显示作为两个互不影响的设置页面。
- 外观新增经典、海洋、森林与日落颜色主题。
- 任务显示新增舒适/紧凑外观、默认排序、已完成任务、进度百分比和任务备注开关。
- 搜索栏改为独立胶囊输入框与圆形关闭按钮，点击关闭按钮可收起键盘并保留搜索内容。

### English

- Added a dedicated unit-test target for month-end, leap-day, DST, time-zone, biweekly, long-timeline, and rolling-reminder boundaries.
- Fixed monthly recurrence skipping short months and corrected February 29 behavior for yearly month intervals.
- Fixed this-and-future edits so they split into an independent recurring series while preserving completed history.
- Added recurrence exclusions so deleted occurrences stay deleted; undo removes the exclusion consistently.
- Fixed future-series deletion so infinite recurrences stay truncated; undo restores the original recurrence rule.
- Added stable calendar-day identifiers for deadlines and planned dates across time-zone changes.
- Unified scheduling around the nearest 48-request rolling queue after series creation, editing, import, and undo.
- Refreshed notification authorization when the app becomes active and preserved valid snoozes during ordinary queue reconciliation.
- Added transactional rollback when an import save fails.
- Standardized backups on version 8 and removed v1, v2, v3, and v7 compatibility before public release.
- Added SwiftData, fetch, and backup performance coverage for 2,000 tasks.
- Fixed recurring tasks being imported again after their task or series UUID changed by matching each occurrence on title, subject, type, and occurrence date while preserving distinct dates.
- Import previews now count duplicate recurring occurrences inside the same backup, and Skip Duplicates imports only one copy.
- Merged Assignment and Coursework so IGCSE creation no longer shows duplicate categories, and Assignment now uses the former Coursework icon.
- Fixed empty weeks showing a misleading busiest day; busiest-day calculations now require scheduled tasks.
- Removed glass cards from Today and This Week empty states in favor of lightweight text directly on the background.
- Reduced the Today empty state to “Nothing Planned Today” and removed the Planned Date instruction.
- Added Appearance settings for system, light, or dark display modes.
- Added Aurora, Sky, Mint, and Rose backgrounds plus blue, green, amber, and pink accents, saved locally and applied immediately.
- Added one-tap appearance reset.
- Restored a dedicated Settings entry with separate Appearance and Task Display pages.
- Added Classic, Ocean, Forest, and Sunset color themes.
- Added comfortable/compact task layouts, default sorting, and toggles for completed tasks, progress percentages, and notes.
- Reworked search into a capsule field with a separate circular close button that dismisses the keyboard without clearing the query.

## 1.4 - 2026-07-11

### 中文

- 新增本地通知与多重提醒，支持截止前 7/3/1 天、当天、逾期和自定义时间。
- 支持通知权限状态、系统设置入口、完成或删除时取消提醒，以及 1 小时后/明天再提醒。
- 新增重复任务系列，支持每日、每周指定星期、每两周、每月、自定义间隔、结束日期和重复次数。
- 重复任务支持仅本次、本次及以后、整个系列三种编辑和删除范围。
- 新增快速新建，并记忆最近使用的科目、任务类型、日期与提醒偏好。
- 新增 Planned Date，并提供今日和本周执行视图，区分计划完成日期与最终 Deadline。
- 删除任务后支持撤销；破坏性操作前自动保存最近一次本地备份。
- 导入前显示任务数与重复数，并支持跳过重复、覆盖相同任务或全部作为新任务导入。
- JSON 备份格式升级到版本 7，包含提醒、重复系列与 Planned Date。
- 补齐上述功能的英文、简体中文与日文本地化。

### English

- Added local multi-reminders for seven, three, or one day before a deadline, the due date, overdue dates, and custom times.
- Added permission-aware notification settings, Settings recovery, automatic cancellation, and one-hour/tomorrow snooze actions.
- Added recurring task series with daily, selected weekday, biweekly, monthly, custom interval, end-date, and occurrence-count rules.
- Added occurrence-only, this-and-future, and entire-series edit/delete scopes.
- Added Quick Create with remembered subject, task type, date, and relative-reminder preferences.
- Added Planned Date plus Today and This Week execution views, distinct from final deadlines.
- Added deletion undo and automatic local backups before destructive operations.
- Added import previews and duplicate handling through skip, overwrite, or import-as-new strategies.
- Upgraded JSON backups to version 7 with reminders, recurrence, and Planned Date.
- Completed English, Simplified Chinese, and Japanese localization for the new workflows.

## Unreleased - 2026-07-10

### 中文

- 完成任务详情、编辑、完成、重新打开、删除和优先级闭环。
- 首页 Current Focus 结合完成状态、优先级和截止日期选择重点任务。
- 为阶段型任务加入可持久化的学术时间线，并支持在详情页按顺序推进阶段。
- 加入 IA、EE、TOK、CAS 以及 IGCSE Practical、Revision 工作流模板。
- 时间线进度接入首页科目进度计算。
- JSON 备份格式升级到版本 3。
- 补充新增任务类型、阶段和界面的英文、简体中文与日文文案。
- 新增科目 Dashboard，集中展示科目任务、进度、完成率和近期截止日期。
- 搜索支持按科目、任务类型、截止状态、完成状态和优先级筛选。
- 首页新增本周完成、最活跃科目、未来七天负载和逾期数量统计。
- App 内日历支持月份切换、按日查看截止任务和进入任务详情，不接入系统日历。

### English

- Completed the task detail, editing, completion, reopening, deletion, and priority workflow.
- Updated Current Focus to consider completion, priority, and deadline ordering.
- Added persistent academic timelines for stage-based tasks with sequential milestone controls.
- Added IA, EE, TOK, CAS, and IGCSE Practical and Revision workflow templates.
- Connected timeline completion to subject progress calculations on Home.
- Upgraded JSON backups to version 3.
- Added English, Simplified Chinese, and Japanese strings for the new task types and milestones.
- Added subject dashboards for task totals, progress, completion, and upcoming deadlines.
- Added subject, type, deadline, completion, and priority filters to Search.
- Added weekly completion, most active subject, seven-day workload, and overdue statistics.
- Enhanced the in-app calendar with month navigation and per-day task browsing without system calendar access.

## 1.2 - 2026-07-08

### 中文

Planora 1.2 将 App 从视觉原型推进为可用的学术任务规划基础版本。本版本保留现有 SwiftUI 和系统 TabView 设计，并加入 SwiftData 驱动的真实任务创建与首页展示。

#### 新增

- 新增 SwiftData `PlanoraTask` 持久化模型。
- 新增任务类型：Assignment、IA、EE、TOK、CAS、Exam、Event、Custom。
- 新增加号 tab 的 `Create New` 入口，支持选择任务类型。
- 新增任务创建表单，包含标题、科目、Deadline、进度、备注和保存。
- 创建表单会根据任务类型和用户当前科目预设标题、Deadline、进度类型和阶段。
- 新增 Deadline / No deadline 两种任务模式。
- 新增百分比进度和阶段式进度两种 Progress State。
- 首页改为从 SwiftData 读取真实任务，保存后自动显示到 Home。
- 新增无任务空状态，不再展示静态假任务。
- 无任务时隐藏 Learning Progress 和 Calendar Preview，避免显示假数据。

#### 改进

- Upcoming Tasks 区分 Deadline 与 Progress / Stage。
- Learning Progress 区分 Subject Progress 与 Task Completion，并只从真实任务聚合。
- Calendar Preview 改为根据真实任务 deadline 生成事件预览。

### English

Planora 1.2 turns the app from a visual prototype into a functional academic task-planning foundation. It preserves the existing SwiftUI and system TabView design while adding real SwiftData-backed task creation and dashboard rendering.

#### Added

- Added the SwiftData `PlanoraTask` persistence model.
- Added task types: Assignment, IA, EE, TOK, CAS, Exam, Event, Custom.
- Added the `Create New` flow from the prominent plus tab.
- Added a task creation form with title, subject, deadline, progress, notes, and save.
- Creation forms now use task-type and selected-subject defaults for title, deadline, progress type, and stages.
- Added deadline and no-deadline task modes.
- Added percentage and stage-based progress states.
- Updated Home to read real SwiftData tasks and refresh after saving.
- Added an empty task state instead of static fake tasks.
- Hid Learning Progress and Calendar Preview when there are no tasks, avoiding fake data.

#### Improved

- Upcoming Tasks now separates Deadline from Progress / Stage.
- Learning Progress now separates Subject Progress from Task Completion and is aggregated from real tasks only.
- Calendar Preview now derives events from real task deadlines.

## 1.1.1 - 2026-07-08

### 中文

Planora 1.1.1 是底栏实现修正版，改用系统 TabView / Liquid Glass Tab Bar，交由 iOS 27 SDK 处理底栏外观、位置和按压反馈。

#### 改进

- 删除自绘 FloatingGlassTabBar，不再手动绘制底部玻璃背景栏。
- 改用 SwiftUI 系统 TabView / Tab API，让系统提供 Liquid Glass Tab Bar 外观。
- 底栏位置改由系统 safe area 和 tab bar 行为管理，避免手动 padding / offset 造成不同机型偏差。
- 中间“新建”入口改用系统 prominent tab role，保留更突出的加号入口。
- 1.1.1 验证范围收敛到关键 iPhone 构建和视觉路径。

### English

Planora 1.1.1 replaces the custom tab bar with the system TabView / Liquid Glass Tab Bar so the iOS 27 SDK owns the tab appearance, placement, and press feedback.

#### Improved

- Removed the custom FloatingGlassTabBar and stopped drawing a manual glass background bar.
- Switched to SwiftUI's system TabView / Tab API so the system provides the Liquid Glass Tab Bar appearance.
- Let system safe area and tab bar behavior manage bottom placement instead of manual padding / offsets.
- Switched the centered Create entry to the system prominent tab role, preserving a stronger plus entry point.
- Focused 1.1.1 verification on the key iPhone build and visual path.

## 1.1 - 2026-07-07

### 中文

Planora 1.1 是第一个完整的 SwiftUI 视觉基础版本。本版本重点完成欢迎流程、主页样式、个人页样式和底部导航体验，为之后的真实任务管理功能打好结构。

#### 新增

- 新增欢迎动画首屏。
- 新增 Apple 风格的功能介绍页，内容直接融入背景，避免过度装饰。
- 新增用户名录入流程，主页显示 `Hello 用户名`。
- 新增 IB / IGCSE 课程体系选择。
- 新增科目与额外学习内容选择。
- 新增主页默认样式，包含重点任务、即将到来的任务、学习进度和日历预览。
- 新增“我的”页面，展示用户、课程、科目数量和默认设置区域。
- 新增两项式玻璃底栏，包含“首页”“我的”和中间新建按钮。
- 新增可拖动的底栏选中态，切换 tab 时使用平滑动画。

#### 改进

- 调整底栏选中玻璃的深度和文字颜色，在浅色背景下更清晰。
- 改进底栏选中胶囊和中间新建按钮的按压交互玻璃反馈。
- 修复底栏选中项向右拖动时被 tab 内部点击手势抢占的问题。
- 中间新建按钮改为清单加号视觉，更接近提醒事项类创建入口。
- 修复 macOS 下不可用的 iOS navigation bar API 调用。
- 更新 bundle identifier，避免开发者账号注册冲突。
- 将版本号更新为 1.1，build number 更新为 2。

#### 当前限制

- 任务创建、任务详情、真实日历同步等内部功能尚未实现。
- 主页数据仍为默认展示数据，用于确认 1.1 的视觉和流程。

### English

Planora 1.1 is the first complete SwiftUI visual foundation release. It focuses on the welcome flow, dashboard styling, profile styling, and floating navigation experience, while leaving deeper task-management functionality for later versions.

#### Added

- Added animated welcome screen.
- Added Apple-style feature introduction screen with content embedded directly into the background.
- Added username entry flow, with the dashboard greeting using the entered name.
- Added IB / IGCSE curriculum selection.
- Added subject and extra learning selection.
- Added dashboard visual shell with focus task, upcoming tasks, learning progress, and calendar preview.
- Added profile screen with user, curriculum, subject count, and placeholder settings sections.
- Added two-item floating glass tab bar with Home, Profile, and a centered create button.
- Added draggable selected tab indicator with smooth tab switching animation.

#### Improved

- Darkened the selected glass indicator and selected label color for better contrast on light backgrounds.
- Improved press interaction glass feedback for the selected tab capsule and centered create button.
- Fixed the selected tab drag gesture being intercepted by internal tab tap controls.
- Changed the center create button to a checklist-plus visual, closer to a Reminders-style creation affordance.
- Fixed unavailable iOS navigation bar API usage on macOS.
- Updated bundle identifier to avoid development team registration conflicts.
- Updated app version to 1.1 and build number to 2.

#### Current Limitations

- Task creation, task details, and real calendar sync are not implemented yet.
- Dashboard content still uses default display data to validate the 1.1 visual flow.
