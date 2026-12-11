import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'glyphs.dart';
import 'managebac.dart';
import 'managebac_sync.dart';
import 'windows_updater.dart';
import 'workspace.dart';

const kPrivacyRevision = 2;

const _ibSubjects = [
  'Mathematics AA HL',
  'Mathematics AA SL',
  'Mathematics AI HL',
  'Mathematics AI SL',
  'English A: Language and Literature HL',
  'English B SL',
  'English B HL',
  'Chinese A: Language and Literature HL',
  'Chinese B SL',
  'Physics HL',
  'Physics SL',
  'Chemistry HL',
  'Chemistry SL',
  'Biology HL',
  'Biology SL',
  'Computer Science HL',
  'Computer Science SL',
  'Economics HL',
  'Economics SL',
  'Business Management HL',
  'History HL',
  'Geography HL',
  'Psychology HL',
  'Global Politics HL',
  'Visual Arts HL',
  'TOK',
  'EE',
  'CAS',
];

const _igcseSubjects = [
  'Mathematics',
  'English',
  'Additional Mathematics',
  'Physics',
  'Chemistry',
  'Biology',
  'Computer Science',
  'Economics',
  'Business',
  'Geography',
  'History',
  'Global Perspectives',
  'Psychology',
  'Art & Design',
  'Design & Technology',
  'Music',
  'Drama',
  'Chinese First Language',
  'Chinese Second Language',
];

const _requiredIb = {'TOK', 'EE', 'CAS'};
const _requiredIgcse = {'Mathematics', 'English'};
const _extraLearningBuiltIn = ['补习', '竞赛', '语言学习'];

String _tr(BuildContext context, String en, String zh) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

bool shouldShowWelcomeScreen(RecordData prefs) {
  final rev = (prefs['acceptedPrivacyRevision'] as num?)?.toInt() ?? 0;
  if (rev < kPrivacyRevision) return true;
  return string(prefs, 'lastSeenWhatsNewVersion') != kWindowsAppVersion;
}

bool shouldShowOnboardingFlow(RecordData prefs) =>
    prefs['onboardingCompleted'] != true;

/// Full-screen Mac `PlanoraPrivacyWelcome` + What's New page for Windows.
class PlanoraWelcomeScreen extends StatefulWidget {
  final bool isUpgrade;
  final VoidCallback onContinue;
  final VoidCallback? onDecline;

  const PlanoraWelcomeScreen({
    super.key,
    required this.isUpgrade,
    required this.onContinue,
    this.onDecline,
  });

  @override
  State<PlanoraWelcomeScreen> createState() => _PlanoraWelcomeScreenState();
}

class _PlanoraWelcomeScreenState extends State<PlanoraWelcomeScreen> {
  bool _hasAgreed = false;

  void _showDocument({required bool privacy}) {
    unawaited(
      showDialog<void>(
        context: context,
        builder: (_) => PlanoraAgreementDialog(privacy: privacy),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String en, String zh) => _tr(context, en, zh);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canProceed = widget.isUpgrade || _hasAgreed;
    final isMobile = Platform.isAndroid || Platform.isIOS;
    final compact = isMobile || MediaQuery.sizeOf(context).width < 600;

    Widget feature(Glyph icon, String title, String detail) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 36,
          height: 34,
          child: Align(
            alignment: Alignment.topLeft,
            child: Mark(icon, size: 24, color: colors.primary),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.4,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: dark ? const Color(0xff191a1d) : const Color(0xfff5f6f8),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              compact ? 20 : 32,
              compact ? 20 : 40,
              compact ? 20 : 32,
              compact ? 32 : 48,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Planora $kWindowsAppVersion',
                    style: TextStyle(
                      fontSize: compact ? 28 : 34,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    t("What's New", '新功能'),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  SizedBox(height: compact ? 20 : 28),
                  feature(
                    Glyph.palette,
                    isMobile
                        ? t(
                            'Slimmer App Size & Instant GPU Memory Freeing',
                            '安装包瘦身减重与雨雾显存即时释放',
                          )
                        : t(
                            'Lean Architecture & Instant GPU Texture Release',
                            '2.6.0 轻量化减重与雨雾资源即时释放',
                          ),
                    isMobile
                        ? t(
                            'Enabled R8 shrinking, resource pruning, compressed droplet textures, and reference-counted GPU texture disposal when Rainy Glass is turned off.',
                            '启用 Android R8 代码压缩与资源裁剪、精简纹理体积，关闭雨雾外观后自动销毁底层 GPU 图像纹理。',
                          )
                        : t(
                            'Compressed glass droplet textures, upgraded Glisse optical clarity, and automatically disposes Rainy Glass GPU textures whenever disabled.',
                            '精简着色纹理体积并升级 Glisse 液态玻璃通透度，关闭雨雾外观后即刻释放底层 GPU 图像资源。',
                          ),
                  ),
                  const SizedBox(height: 20),
                  feature(
                    isMobile ? Glyph.refresh : Glyph.film,
                    isMobile
                        ? t(
                            'iPhone-Style Settings, Glisse Bar & Android OTA',
                            'iPhone 风格设置、Glisse 底栏与专属更新',
                          )
                        : t(
                            '24fps Rainy Shader, Writing Capture & Silent Sync',
                            '24fps 低耗雨雾、写作取证与静默全量同步',
                          ),
                    isMobile
                        ? t(
                            'Grouped iOS Settings on phones, floating Glisse capsule tab bar, 24fps seamless rain shader, and dedicated Android APK updater.',
                            '直板手机配备 iPhone 风格分组设置页与悬浮 Glisse 液态玻璃底栏，结合 24fps 无缝雨雾与专属 Android 更新通道。',
                          )
                        : t(
                            'Smooth 24fps seamless rain shader with translucent Settings dialog, EE foreground app duration capture, and A4 Storyboard PDF export.',
                            '24fps 无缝雨雾结合磨砂半透明设置弹窗，支持 EE 写作前台应用时长采集与故事板导出。',
                          ),
                  ),
                  const SizedBox(height: 20),
                  feature(
                    Glyph.sparkles,
                    isMobile
                        ? t(
                            'Accurate Low-Grade Trigger & Planora AI',
                            '低分精准判定与重构 Planora AI',
                          )
                        : t(
                            'Accurate Low-Grade Baseline & 3-Vendor GPU AI',
                            '低分基线判定与三卡本地 AI 加速',
                          ),
                    isMobile
                        ? t(
                            'Baseline-seeded ManageBac ≤4 score detection without false sub-score triggers, alongside DeepSeek, OpenAI, Qwen, and Kimi support.',
                            '首次同步建立历史成绩基线，准确识别 ManageBac ≤4 分总评，配合多模型切换与 Markdown 表格渲染。',
                          )
                        : t(
                            'Baseline-seeded ManageBac ≤4 grade detection paired with CUDA/Vulkan/SYCL local GGUF inference and single-API model switching.',
                            '准确识别 ManageBac ≤4 分总评并支持三卡本地 GPU 加速与单 API 切换模型。',
                          ),
                  ),
                  SizedBox(height: compact ? 22 : 30),
                  Text(
                    isMobile
                        ? t(
                            'Learning content stays on this device. External AI providers only receive requests when you choose and send them.',
                            '学习内容仅保存在本机设备；仅当你主动发送对话时，才会将当前请求发往你选择的外部 AI 服务商。',
                          )
                        : t(
                            'Learning content stays on this PC. Local GPU AI never sends data to the cloud; external providers only receive requests when you choose them.',
                            '学习内容保存在本机 Windows 设备。本地离线模型不会上传任何数据；仅当你主动启用外部 API 时，才会将相应请求直接发给该服务商。',
                          ),
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      TextButton(
                        onPressed: () => _showDocument(privacy: false),
                        child: Text('${t("Planora User Agreement", "Planora 用户协议")} >'),
                      ),
                      TextButton(
                        onPressed: () => _showDocument(privacy: true),
                        child: Text('${t("Planora Privacy Policy", "Planora 隐私政策")} >'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (widget.isUpgrade)
                    Text(
                      t(
                        'Choosing Agree and Continue confirms that you accept both documents.',
                        '点击「同意并继续」即表示你接受上述两份文件。',
                      ),
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onSurfaceVariant,
                      ),
                    )
                  else
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _hasAgreed,
                      onChanged: (v) => setState(() => _hasAgreed = v ?? false),
                      title: Text(
                        t(
                          'I agree to the User Agreement and Privacy Policy',
                          '我同意《用户协议》和《隐私政策》',
                        ),
                        style: const TextStyle(fontSize: 13.5),
                      ),
                    ),
                  const SizedBox(height: 18),
                  Center(
                    child: Column(
                      children: [
                        SizedBox(
                          width: compact ? double.infinity : 290,
                          height: 44,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              shape: const StadiumBorder(),
                            ),
                            onPressed: canProceed ? widget.onContinue : null,
                            child: Text(
                              widget.isUpgrade
                                  ? t('Agree and Continue', '同意并继续')
                                  : t('Continue', '继续'),
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed:
                              widget.onDecline ??
                              () {
                                exit(0);
                              },
                          child: Text(t('Decline and Quit', '拒绝并退出')),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PlanoraAgreementDialog extends StatelessWidget {
  final bool privacy;
  const PlanoraAgreementDialog({super.key, required this.privacy});

  @override
  Widget build(BuildContext context) {
    String t(String en, String zh) => _tr(context, en, zh);
    final isMobile = Platform.isAndroid || Platform.isIOS;
    return AlertDialog(
      title: Text(
        privacy
            ? t('Planora Privacy Policy', 'Planora 隐私政策')
            : t('Planora User Agreement', 'Planora 用户协议'),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SingleChildScrollView(
          child: Text(
            privacy
                ? (isMobile
                    ? t(
                        '1. Local Data: Tasks, notes, courses, attendance, profile information, notices, and settings stay on your device.\n\n'
                            '2. Planora AI: When you send a prompt using an external API, only that conversation request and any attached context are sent directly to your configured provider.\n\n'
                            '3. ManageBac & Web Search: Sign-in connects directly to official ManageBac inside local WebView storage; web search sends only sanitized search keywords when enabled.',
                        '1. 本机存储：任务、笔记、课程、出勤、个人资料、通知与设置均保存在你的设备本地，不上传至任何第三方分析服务器。\n\n'
                            '2. Planora AI：仅当你主动选择外部模型 API 并发送对话时，当前请求及随附上下文才会直接发送至所选服务商。\n\n'
                            '3. ManageBac 与联网搜索：官方登录直接通过本机内置浏览器与学校站点通信；联网搜索默认关闭，开启后仅发送脱敏检索词。',
                      )
                    : t(
                        '1. Local Data: Tasks, notes, courses, attendance, profile information, notices, and settings stay on your Windows PC.\n\n'
                            '2. Planora AI: Local GGUF inference runs offline on your GPU/CPU. When you choose an external API, requests go directly to that provider and keys are protected via Windows DPAPI.\n\n'
                            '3. ManageBac & Web Search: Sign-in connects directly to official ManageBac inside local WebView2 storage; web search sends only sanitized search keywords when enabled.',
                        '1. 本机存储：任务、笔记、课程、出勤、个人资料、通知与设置均保存在你的 Windows 设备，不上传至任何第三方分析服务器。\n\n'
                            '2. Planora AI：本地 GGUF 模型全程离线运行；仅当你选择外部模型 API 时才将当前请求发往所选服务商，密钥受 Windows DPAPI 加密保护。\n\n'
                            '3. ManageBac 与联网搜索：官方登录直接通过本机 WebView2 与学校站点通信；联网搜索默认关闭，开启后仅发送脱敏检索词。',
                      ))
                : t(
                    '1. Using Planora: Planora helps organize courses, assignments, and schedules. Keep backups of important tasks and always verify deadlines against your official ManageBac page.\n\n'
                        '2. AI Suggestions: Task extraction and priority suggestions are advisory; review schedules before applying them.\n\n'
                        '3. Updates: Optional software updates are managed in Settings -> Software Update.',
                    '1. 使用 Planora：用于规划个人学习与作业。重要任务建议保留 JSON 备份，截止日期与要求请以学校 ManageBac 官方页面为准。\n\n'
                        '2. 核对 AI 建议：任务提取、日程安排与优先级建议仅供参考，应用前请复核。\n\n'
                        '3. 更新与选择：软件与更新设置均可在「设置 -> 软件更新」中自由管理。',
                  ),
            style: const TextStyle(height: 1.5),
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('Done', '完成')),
        ),
      ],
    );
  }
}

/// 4-step Mac onboarding flow for Windows (skips entrance video animation).
class PlanoraOnboardingFlow extends StatefulWidget {
  final Workspace db;
  final VoidCallback onFinished;

  const PlanoraOnboardingFlow({
    super.key,
    required this.db,
    required this.onFinished,
  });

  @override
  State<PlanoraOnboardingFlow> createState() => _PlanoraOnboardingFlowState();
}

class _PlanoraOnboardingFlowState extends State<PlanoraOnboardingFlow> {
  int _step = 0; // 0: Features, 1: Name, 2: Curriculum, 3: Subjects
  bool _manualFocused = true;
  bool _openingManageBac = false;
  late final TextEditingController _nameController = TextEditingController(
    text: string(widget.db.preferences, 'name'),
  );
  late String _curriculum = string(
    widget.db.preferences,
    'curriculum',
    'IB',
  ).toUpperCase();
  late final Set<String> _selectedSubjects = {'Physics HL', 'Mathematics AA HL', 'English B SL', 'TOK', 'EE', 'CAS'};
  final List<String> _customSubjects = [];
  final Set<String> _selectedExtra = {};
  final List<String> _customExtra = [];

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  List<String> get _builtIn =>
      _curriculum == 'IGCSE' ? _igcseSubjects : _ibSubjects;
  Set<String> get _required =>
      _curriculum == 'IGCSE' ? _requiredIgcse : _requiredIb;

  void _selectCurriculum(String cur) {
    setState(() {
      _curriculum = cur;
      final valid = _builtIn.toSet();
      _selectedSubjects.removeWhere((s) => !valid.contains(s) && !_customSubjects.contains(s));
      _selectedSubjects.addAll(_required);
      if (cur == 'IB' && _selectedSubjects.length == _requiredIb.length) {
        _selectedSubjects.addAll(['Physics HL', 'Mathematics AA HL', 'English B SL']);
      }
    });
  }

  Future<void> _connectManageBac() async {
    if (_openingManageBac) return;
    _openingManageBac = true;
    try {
      setState(() => _manualFocused = false);
      final completed = await showManageBacBrowser<bool>(
        context: context,
        barrierDismissible: true,
        builder: (_) => ManageBacConnectionFlowDialog(
          db: widget.db,
          syncMode: ManageBacSyncMode.full,
          allowSkip: true,
          onSkip: () {},
          onWorkspaceUpdated: () {},
        ),
      );
      if (completed == true && mounted) {
        await _finishOnboarding();
      } else if (mounted) {
        setState(() => _manualFocused = true);
      }
    } finally {
      _openingManageBac = false;
    }
  }

  Future<void> _addCustomItem({required bool isExtra}) async {
    final ctrl = TextEditingController();
    String t(String en, String zh) => _tr(context, en, zh);
    final added = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isExtra
              ? t('Custom Extra Learning', '添加其他学习项目')
              : t('Custom Subject', '添加自定义科目'),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: isExtra
                ? t('For example: Art Portfolio', '例如：竞赛集训')
                : t('For example: Astronomy', '例如：天文学'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t('Cancel', '取消')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(t('Add', '添加')),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (added != null && added.isNotEmpty && mounted) {
      setState(() {
        if (isExtra) {
          if (!_customExtra.contains(added)) _customExtra.add(added);
          _selectedExtra.add(added);
        } else {
          if (!_customSubjects.contains(added)) _customSubjects.add(added);
          _selectedSubjects.add(added);
        }
      });
    }
  }

  Future<void> _finishOnboarding() async {
    final trimmed = _nameController.text.trim();
    await widget.db.savePrefs({
      if (trimmed.isNotEmpty) 'name': trimmed,
      'curriculum': _curriculum,
      'selectedSubjects': _selectedSubjects.toList(),
      'selectedExtraLearning': _selectedExtra.toList(),
      'onboardingCompleted': true,
    });
    widget.onFinished();
  }

  Future<void> _skipOnboarding() async {
    final trimmed = _nameController.text.trim();
    await widget.db.savePrefs({
      if (trimmed.isNotEmpty) 'name': trimmed,
      'curriculum': _curriculum,
      if (_selectedSubjects.isNotEmpty)
        'selectedSubjects': _selectedSubjects.toList(),
      if (_selectedExtra.isNotEmpty)
        'selectedExtraLearning': _selectedExtra.toList(),
      'onboardingCompleted': true,
    });
    if (mounted) widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    String t(String en, String zh) => _tr(context, en, zh);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? const Color(0xff191a1d) : const Color(0xfff5f6f8);
    final cardBg = dark ? const Color(0xff232428) : Colors.white;
    final border = dark
        ? Colors.white.withValues(alpha: .10)
        : Colors.black.withValues(alpha: .09);

    final compact = MediaQuery.sizeOf(context).width < 600;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(compact ? 18 : 24, 12, compact ? 18 : 24, 0),
              child: Row(
                children: [
                  Text(
                    '${_step + 1} / 4',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => unawaited(_skipOnboarding()),
                    child: Text(t('Skip Setup', '跳过初始化')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 660),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: compact ? 18 : 32,
                      vertical: compact ? 12 : 20,
                    ),
                    child: switch (_step) {
                      0 => _buildFeatures(t, colors),
                      1 => _buildName(t, colors, cardBg, border),
                      2 => _buildCurriculum(t, colors, cardBg, border),
                      _ => _buildSubjects(t, colors, cardBg, border),
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatures(String Function(String, String) t, ColorScheme colors) {
    Widget row(Glyph icon, String title, String detail) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Mark(icon, size: 24, color: colors.primary),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(detail, style: TextStyle(fontSize: 13.5, color: colors.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );

    return Center(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/planora.png', width: 72, height: 72),
            const SizedBox(height: 16),
            const Text('Planora', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
              t(
                'Your IB & IGCSE tasks, ManageBac courses, and study assistant in one place.',
                '集中管理 IB / IGCSE 作业任务、ManageBac 课程与智能学习规划助手。',
              ),
              style: TextStyle(fontSize: 15, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            row(
              Glyph.tasks,
              t('Smart Task Planning', '智能任务规划'),
              t('Track progress, priority, subtasks, and recurring deadlines cleanly.', '清晰追踪任务进度、紧迫度优先级、子步骤与重复日程。'),
            ),
            const SizedBox(height: 18),
            row(
              Glyph.courses,
              t('Courses & ManageBac Sync', '课程与 ManageBac 同步'),
              t('One-click sign-in reads courses, units, tasks, messages, and timetable.', '一键登录即同步课程单元、全科任务、老师原文、通知与课表。'),
            ),
            const SizedBox(height: 18),
            row(
              Glyph.attendance,
              t('Weekly Attendance & Progress', '出勤与学习进度'),
              t('Keep visual overview of attendance records and subject completion.', '直观查看每周课堂出勤统计与各科目学习进度。'),
            ),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                onPressed: () => setState(() => _step = 1),
                child: Text(t('Get Started →', '开始使用 →')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildName(
    String Function(String, String) t,
    ColorScheme colors,
    Color cardBg,
    Color border,
  ) {
    final valid = _nameController.text.trim().isNotEmpty;
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: Image.asset('assets/planora.png', width: 64, height: 64)),
            const SizedBox(height: 16),
            Text(
              t('What should we call you?', '我们该如何称呼你？'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              t('This name will appear on your home page.', '此名字将显示在你的首页问候语中。'),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: border),
              ),
              child: TextField(
                controller: _nameController,
                autofocus: true,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) {
                  if (_nameController.text.trim().isNotEmpty) {
                    setState(() => _step = 2);
                  }
                },
                decoration: InputDecoration(
                  border: InputBorder.none,
                  hintText: t('Your name', '输入你的名字'),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(() => _step = 0),
                  child: Text(t('Back', '返回')),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: valid ? () => setState(() => _step = 2) : null,
                  child: Text(t('Continue →', '继续 →')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurriculum(
    String Function(String, String) t,
    ColorScheme colors,
    Color cardBg,
    Color border,
  ) {
    Widget card(String id, String title, String subtitle) {
      final selected = _curriculum == id;
      return InkWell(
        onTap: () => _selectCurriculum(id),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? colors.primary : border,
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: colors.primary.withValues(alpha: .12),
                ),
                child: Center(
                  child: Mark(Glyph.courses, size: 22, color: colors.primary),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(subtitle, style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
                  ],
                ),
              ),
              if (selected) Mark(Glyph.check, size: 18, color: colors.primary),
            ],
          ),
        ),
      );
    }

    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              t('Choose Curriculum', '选择课程体系'),
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              t('You can change this later in Settings.', '你随时可以在设置中切换。'),
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            card('IB', 'IB Diploma Programme', t('HL/SL subjects, TOK, EE & CAS', '包含 HL/SL 课程及 TOK、EE、CAS 核心要求')),
            const SizedBox(height: 12),
            card('IGCSE', 'Cambridge IGCSE', t('Foundation & extended international subjects', '涵盖 IGCSE 国际中学基础与进阶学科')),
            const SizedBox(height: 24),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(() => _step = 1),
                  child: Text(t('Back', '返回')),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () => setState(() => _step = 3),
                  child: Text(t('Continue →', '继续 →')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubjects(
    String Function(String, String) t,
    ColorScheme colors,
    Color cardBg,
    Color border,
  ) {
    final subjects = [..._builtIn, ..._customSubjects];
    final extras = [..._extraLearningBuiltIn, ..._customExtra];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t('Choose Subjects', '选择科目'),
          style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        Text(
          t('Import directly from ManageBac or select your subjects below.', '可直接登录 ManageBac 自动读取，或手动点选你在修的科目。'),
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => unawaited(_connectManageBac()),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: !_manualFocused ? colors.primary : border,
                      width: !_manualFocused ? 1.4 : 1.0,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Mark(Glyph.courses, size: 20, color: colors.primary),
                      const SizedBox(height: 8),
                      Text(t('Import from ManageBac', '从 ManageBac 导入'), style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(t('Read courses and tasks', '自动读取课程与任务'), style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _manualFocused = true),
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _manualFocused ? colors.primary : border,
                      width: _manualFocused ? 1.4 : 1.0,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Mark(Glyph.tasks, size: 20, color: colors.primary),
                      const SizedBox(height: 8),
                      Text(t('Choose Manually', '手动选择'), style: const TextStyle(fontWeight: FontWeight.w600)),
                      Text(t('Select subjects below', '从下方列表勾选科目'), style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$_curriculum ${t("Subjects", "科目")}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in subjects)
                      FilterChip(
                        label: Text(s),
                        selected: _selectedSubjects.contains(s),
                        onSelected: _required.contains(s)
                            ? null
                            : (v) => setState(() {
                                if (v) {
                                  _selectedSubjects.add(s);
                                } else {
                                  _selectedSubjects.remove(s);
                                }
                              }),
                      ),
                    ActionChip(
                      label: Text('+ ${t("Other Subject", "其他科目")}'),
                      onPressed: () => unawaited(_addCustomItem(isExtra: false)),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(t('Extra Learning', '拓展学习'), style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final e in extras)
                      FilterChip(
                        label: Text(e),
                        selected: _selectedExtra.contains(e),
                        onSelected: (v) => setState(() {
                          if (v) {
                            _selectedExtra.add(e);
                          } else {
                            _selectedExtra.remove(e);
                          }
                        }),
                      ),
                    ActionChip(
                      label: Text('+ ${t("Other", "其他")}'),
                      onPressed: () => unawaited(_addCustomItem(isExtra: true)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton(
              onPressed: () => setState(() => _step = 2),
              child: Text(t('Back', '返回')),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: () => unawaited(_skipOnboarding()),
                  child: Text(t('Skip for Now', '暂不连接，直接进入')),
                ),
                FilledButton(
                  onPressed: _selectedSubjects.isNotEmpty
                      ? () => unawaited(_finishOnboarding())
                      : null,
                  child: Text(t('Finish', '完成')),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
