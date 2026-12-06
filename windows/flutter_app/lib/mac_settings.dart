import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import 'assistant.dart';
import 'glass.dart';
import 'glyphs.dart';
import 'local_ai.dart';
import 'rainy_glass.dart';
import 'windows_updater.dart';
import 'workspace.dart';

/// Shared host callbacks connecting [MacSettingsBody], [MacSettingsDialog],
/// and [MacProfileView] back to workspace state in [Desk].
class MacSettingsHost {
  final Workspace db;
  final AiData aiData;
  final WindowsLocalAiManager localAi;
  final Future<void> Function(RecordData patch) savePrefs;
  final Future<void> Function() onRestoreRecovery;
  final Future<void> Function() onImportBackup;
  final Future<void> Function() onExportBackup;
  final Future<void> Function() onSyncManageBac;
  final Future<void> Function() onCheckUpdate;
  final Future<void> Function() onShowWhatsNew;
  final Future<void> Function({required bool privacy}) onShowAgreement;
  final Color Function(String key, bool dark) accentColorFor;
  final VoidCallback onChanged;

  const MacSettingsHost({
    required this.db,
    required this.aiData,
    required this.localAi,
    required this.savePrefs,
    required this.onRestoreRecovery,
    required this.onImportBackup,
    required this.onExportBackup,
    required this.onSyncManageBac,
    required this.onCheckUpdate,
    required this.onShowWhatsNew,
    required this.onShowAgreement,
    required this.accentColorFor,
    required this.onChanged,
  });
}

String _tr(BuildContext context, String en, String zh) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

/// Detects local active HTTP/SOCKS proxy route for Software Update & Model downloads.
String detectActiveProxyRoute({String mode = 'automatic', String customUrl = ''}) {
  if (mode == 'direct') return 'direct';
  if (mode == 'custom') {
    final trimmed = customUrl.trim();
    return trimmed.isEmpty ? 'direct' : trimmed;
  }
  final env = Platform.environment;
  for (final key in [
    'HTTPS_PROXY',
    'https_proxy',
    'HTTP_PROXY',
    'http_proxy',
    'ALL_PROXY',
    'all_proxy',
  ]) {
    final v = (env[key] ?? '').trim();
    if (v.isNotEmpty) return v;
  }
  return 'direct';
}

/// Renders either the user's saved custom avatar (`<db.folder>/avatar.png`) or
/// an initial badge matching macOS `ProfileAvatarView`.
class ProfileAvatar extends StatelessWidget {
  final Workspace db;
  final double size;
  const ProfileAvatar({super.key, required this.db, this.size = 28});

  static File avatarFile(Workspace db) =>
      File('${db.folder.path}${Platform.pathSeparator}avatar.png');

  @override
  Widget build(BuildContext context) {
    final file = avatarFile(db);
    final colors = Theme.of(context).colorScheme;
    final name = string(db.preferences, 'name', 'P').trim();
    final initial = name.isEmpty ? 'P' : name.characters.first.toUpperCase();
    if (!Platform.environment.containsKey('FLUTTER_TEST') && file.existsSync()) {
      return ClipOval(
        child: Image.file(
          file,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(colors, initial),
        ),
      );
    }
    return _fallback(colors, initial);
  }

  Widget _fallback(ColorScheme colors, String initial) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: colors.primary.withValues(alpha: .16),
    ),
    alignment: Alignment.center,
    child: Text(
      initial,
      style: TextStyle(
        color: colors.primary,
        fontSize: size * 0.42,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

// MARK: - macOS Grouped Form Primitives

class MacFormSection extends StatelessWidget {
  final String? title;
  final String? footer;
  final List<Widget> children;

  const MacFormSection({
    super.key,
    this.title,
    this.footer,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final glassOn = LiquidGlassScope.isEnabled(context);
    final cardBg = glassOn
        ? (dark
            ? const Color(0xff1c222e).withValues(alpha: .54)
            : Colors.white.withValues(alpha: .66))
        : (dark ? const Color(0xff27282b) : Colors.white);
    final border = dark
        ? Colors.white.withValues(alpha: glassOn ? .14 : .09)
        : Colors.black.withValues(alpha: glassOn ? .08 : .08);
    final divider = dark
        ? Colors.white.withValues(alpha: .07)
        : Colors.black.withValues(alpha: .07);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null && title!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 6),
            child: Text(
              title!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: border, width: 0.8),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Container(height: 0.8, color: divider),
                  ),
                children[i],
              ],
            ],
          ),
        ),
        if (footer != null && footer!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 6),
            child: Text(
              footer!,
              style: TextStyle(
                fontSize: 11.5,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

class MacFormRow extends StatelessWidget {
  final String label;
  final Glyph? icon;
  final Color? iconColor;
  final Widget trailing;
  final VoidCallback? onTap;

  const MacFormRow({
    super.key,
    required this.label,
    this.icon,
    this.iconColor,
    required this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 42),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: LayoutBuilder(
          builder: (context, constraints) => Row(
            children: [
              if (icon != null) ...[
                Mark(icon!, size: 16, color: iconColor ?? colors.primary),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    color: colors.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.max(80, constraints.maxWidth * 0.56),
                ),
                child: trailing,
              ),
            ],
          ),
        ),
      ),
    );
    return onTap == null
        ? content
        : InkWell(onTap: onTap, child: content);
  }
}

class MacInlineTextField extends StatefulWidget {
  final String initialValue;
  final String placeholder;
  final ValueChanged<String> onSubmitted;
  final double width;

  const MacInlineTextField({
    super.key,
    required this.initialValue,
    this.placeholder = '',
    required this.onSubmitted,
    this.width = 220,
  });

  @override
  State<MacInlineTextField> createState() => _MacInlineTextFieldState();
}

class _MacInlineTextFieldState extends State<MacInlineTextField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );
  late final FocusNode _focus = FocusNode()
    ..addListener(() {
      if (!_focus.hasFocus) widget.onSubmitted(_controller.text);
    });

  @override
  void didUpdateWidget(covariant MacInlineTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue &&
        !_focus.hasFocus &&
        _controller.text != widget.initialValue) {
      _controller.text = widget.initialValue;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    return SizedBox(
      width: screenWidth < 520 ? math.min(widget.width, screenWidth * 0.42) : widget.width,
      height: 29,
      child: TextField(
        controller: _controller,
        focusNode: _focus,
        textAlign: TextAlign.right,
        maxLines: 1,
        onSubmitted: widget.onSubmitted,
        style: TextStyle(fontSize: 13, color: colors.onSurface),
        decoration: InputDecoration(
          hintText: widget.placeholder,
          isDense: true,
          filled: true,
          fillColor: dark
              ? Colors.white.withValues(alpha: .06)
              : Colors.black.withValues(alpha: .04),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 6,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(7),
            borderSide: BorderSide(
              color: dark
                  ? Colors.white.withValues(alpha: .10)
                  : Colors.black.withValues(alpha: .08),
              width: 0.7,
            ),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(7),
            borderSide: BorderSide(
              color: dark
                  ? Colors.white.withValues(alpha: .10)
                  : Colors.black.withValues(alpha: .08),
              width: 0.7,
            ),
          ),
        ),
      ),
    );
  }
}

class MacInlinePicker<T> extends StatelessWidget {
  final T value;
  final List<(T value, String label, Color? dot)> items;
  final ValueChanged<T> onChanged;

  const MacInlinePicker({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final resolvedItem = items.where((e) => e.$1 == value).firstOrNull ?? items.first;

    return PopupMenuButton<T>(
      initialValue: resolvedItem.$1,
      tooltip: resolvedItem.$2,
      color: dark ? const Color(0xff2b2c30) : Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: dark
              ? Colors.white.withValues(alpha: .12)
              : Colors.black.withValues(alpha: .10),
        ),
      ),
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final item in items)
          PopupMenuItem<T>(
            value: item.$1,
            height: 36,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (item.$3 != null) ...[
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: item.$3,
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    item.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: colors.onSurface),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        height: 29,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: dark
              ? Colors.white.withValues(alpha: .08)
              : Colors.black.withValues(alpha: .045),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: .11)
                : Colors.black.withValues(alpha: .09),
            width: 0.7,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (resolvedItem.$3 != null) ...[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: resolvedItem.$3,
                ),
              ),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                resolvedItem.$2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: colors.onSurface),
              ),
            ),
            const SizedBox(width: 6),
            Mark(Glyph.down, size: 12, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class MacToggleRow extends StatelessWidget {
  final String label;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  const MacToggleRow({
    super.key,
    required this.label,
    required this.value,
    this.enabled = true,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return MacFormRow(
      label: label,
      trailing: Transform.scale(
        scale: 0.80,
        alignment: Alignment.centerRight,
        child: Switch(
          value: value,
          onChanged: enabled ? onChanged : null,
        ),
      ),
    );
  }
}

class _MacMenuHoverRow extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  const _MacMenuHoverRow({required this.child, required this.onTap});

  @override
  State<_MacMenuHoverRow> createState() => _MacMenuHoverRowState();
}

class _MacMenuHoverRowState extends State<_MacMenuHoverRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            color: _hovered
                ? (dark
                      ? Colors.white.withValues(alpha: .08)
                      : Colors.black.withValues(alpha: .055))
                : Colors.transparent,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

// MARK: - Sidebar Popover Menus (MacAccountMenu & MacHelpMenu)

/// Floating account popover matching macOS `MacAccountMenu`.
class MacAccountMenu extends StatelessWidget {
  final Workspace db;
  final VoidCallback onOpenProfile;
  final VoidCallback onOpenSettings;

  const MacAccountMenu({
    super.key,
    required this.db,
    required this.onOpenProfile,
    required this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final name = string(db.preferences, 'name');
    final display = name.isEmpty ? _tr(context, 'Profile', '个人资料') : name;

    return _MacPopoverCard(
      dark: dark,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _MacMenuHoverRow(
            onTap: onOpenProfile,
            child: Row(
              children: [
                ProfileAvatar(db: db, size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    display,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                Mark(
                  Glyph.right,
                  size: 13,
                  color: colors.onSurfaceVariant.withValues(alpha: .75),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Divider(
              height: 1,
              color: dark
                  ? Colors.white.withValues(alpha: .09)
                  : Colors.black.withValues(alpha: .08),
            ),
          ),
          _MacMenuHoverRow(
            onTap: onOpenSettings,
            child: Row(
              children: [
                Mark(Glyph.settings, size: 15, color: colors.onSurface),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _tr(context, 'Settings', '设置'),
                    style: TextStyle(fontSize: 13.5, color: colors.onSurface),
                  ),
                ),
                Text(
                  'Ctrl+,',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colors.onSurfaceVariant.withValues(alpha: .75),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Floating help popover matching macOS `MacHelpMenu`.
class MacHelpMenu extends StatelessWidget {
  final ValueChanged<String?> onSelectCategory;
  const MacHelpMenu({super.key, required this.onSelectCategory});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    Widget item(String label, Glyph icon, String? category) => _MacMenuHoverRow(
      onTap: () => onSelectCategory(category),
      child: Row(
        children: [
          Mark(icon, size: 15, color: colors.onSurface),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 13.5, color: colors.onSurface),
            ),
          ),
          Mark(
            Glyph.right,
            size: 13,
            color: colors.onSurfaceVariant.withValues(alpha: .75),
          ),
        ],
      ),
    );

    return _MacPopoverCard(
      dark: dark,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          item(_tr(context, 'Help Center', '帮助中心'), Glyph.help, null),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Divider(
              height: 1,
              color: dark
                  ? Colors.white.withValues(alpha: .09)
                  : Colors.black.withValues(alpha: .08),
            ),
          ),
          item(_tr(context, 'Get Started', '开始使用'), Glyph.sparkles, 'start'),
          item(
            _tr(context, 'ManageBac Sync', 'ManageBac 同步'),
            Glyph.refresh,
            'managebac',
          ),
          item(
            _tr(context, 'Troubleshooting', '故障排查'),
            Glyph.settings,
            'trouble',
          ),
        ],
      ),
    );
  }
}

class _MacPopoverCard extends StatelessWidget {
  final bool dark;
  final Widget child;
  const _MacPopoverCard({required this.dark, required this.child});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: dark ? const Color(0xff292a2e) : const Color(0xfffcfcfd),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: dark
              ? Colors.white.withValues(alpha: .14)
              : Colors.black.withValues(alpha: .10),
          width: 0.8,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? .36 : .14),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        padding: const EdgeInsets.all(6),
        child: child,
      ),
    );
  }
}

// MARK: - Help Center Dialog

class MacHelpCenterDialog extends StatefulWidget {
  final String? initialCategory;
  final Future<void> Function() onOpenWhatsNew;
  const MacHelpCenterDialog({
    super.key,
    this.initialCategory,
    required this.onOpenWhatsNew,
  });

  @override
  State<MacHelpCenterDialog> createState() => _MacHelpCenterDialogState();
}

class _MacHelpCenterDialogState extends State<MacHelpCenterDialog> {
  late String _category = widget.initialCategory ?? 'start';

  @override
  Widget build(BuildContext context) {
    String t(String en, String zh) => _tr(context, en, zh);
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: SizedBox(
        width: 560,
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Mark(Glyph.help, size: 20, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t('Planora Help Center', 'Planora 帮助中心'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Mark(Glyph.close, size: 15),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LiquidSegmentedControl<String>(
                value: _category,
                values: const ['start', 'managebac', 'trouble'],
                label: (c) => switch (c) {
                  'start' => t('Get Started', '开始使用'),
                  'managebac' => t('ManageBac Sync', 'ManageBac 同步'),
                  _ => t('Troubleshooting', '故障排查'),
                },
                onChanged: (v) => setState(() => _category = v),
              ),
              const SizedBox(height: 16),
              if (_category == 'start')
                MacFormSection(
                  children: [
                    MacFormRow(
                      label: t('New Task', '新建任务'),
                      trailing: Text('Ctrl+N', style: TextStyle(color: colors.onSurfaceVariant)),
                    ),
                    MacFormRow(
                      label: t('Search Tasks', '搜索任务'),
                      trailing: Text('Ctrl+F', style: TextStyle(color: colors.onSurfaceVariant)),
                    ),
                    MacFormRow(
                      label: t('Open Settings', '打开设置'),
                      trailing: Text('Ctrl+,', style: TextStyle(color: colors.onSurfaceVariant)),
                    ),
                  ],
                )
              else if (_category == 'managebac')
                MacFormSection(
                  footer: t(
                    'Planora signs into your official school ManageBac inside Edge WebView2 without storing your password.',
                    'Planora 通过内置 Edge WebView2 登录你的学校 ManageBac 页面，不保存账号密码。',
                  ),
                  children: [
                    MacFormRow(
                      label: t(
                        'Go to Courses -> ManageBac or click Settings -> ManageBac -> Sign In and Sync.',
                        '前往“课程 -> ManageBac”，或在“设置 -> ManageBac”中点击“登录并同步”。',
                      ),
                      trailing: const SizedBox.shrink(),
                    ),
                  ],
                )
              else
                MacFormSection(
                  children: [
                    MacFormRow(
                      label: t(
                        'Local AI models work offline with CUDA (NVIDIA), Vulkan/ROCm (AMD), or Vulkan/SYCL (Intel).',
                        '本地离线 AI 模型支持 NVIDIA CUDA、AMD Vulkan/ROCm 与 Intel Vulkan/SYCL 显卡加速。',
                      ),
                      trailing: const SizedBox.shrink(),
                    ),
                  ],
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  TextButton(
                    onPressed: () {
                      Navigator.pop(context);
                      unawaited(widget.onOpenWhatsNew());
                    },
                    child: Text(
                      t(
                        "What's New ($kWindowsAppVersion)",
                        '查看 $kWindowsAppVersion 更新日志',
                      ),
                    ),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(t('Done', '完成')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// MARK: - Profile Workspace View (MacProfileView parity)

class MacProfileView extends StatefulWidget {
  final MacSettingsHost host;
  final VoidCallback onOpenSettings;
  final GlassCapture? capture;

  const MacProfileView({
    super.key,
    required this.host,
    required this.onOpenSettings,
    this.capture,
  });

  @override
  State<MacProfileView> createState() => _MacProfileViewState();
}

class _MacProfileViewState extends State<MacProfileView> {
  Future<void> _pickAvatar() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Images', extensions: ['png', 'jpg', 'jpeg', 'webp']),
      ],
    );
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    final dest = ProfileAvatar.avatarFile(widget.host.db);
    await dest.parent.create(recursive: true);
    await dest.writeAsBytes(bytes, flush: true);
    await FileImage(dest).evict();
    widget.host.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _resetAvatar() async {
    final dest = ProfileAvatar.avatarFile(widget.host.db);
    if (await dest.exists()) await dest.delete();
    await FileImage(dest).evict();
    widget.host.onChanged();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final db = widget.host.db;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    String t(String en, String zh) => _tr(context, en, zh);
    final name = string(db.preferences, 'name');
    final curriculum = string(db.preferences, 'curriculum', 'IB').toUpperCase();
    final hasCustomAvatar =
        !Platform.environment.containsKey('FLUTTER_TEST') &&
        ProfileAvatar.avatarFile(db).existsSync();

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    GestureDetector(
                      onTap: _pickAvatar,
                      child: ProfileAvatar(db: db, size: 72),
                    ),
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: InkWell(
                        onTap: _pickAvatar,
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: dark
                                ? const Color(0xff2c2d31)
                                : Colors.white,
                            border: Border.all(
                              color: dark
                                  ? Colors.white.withValues(alpha: .16)
                                  : Colors.black.withValues(alpha: .12),
                            ),
                          ),
                          child: Center(
                            child: Mark(
                              Glyph.edit,
                              size: 12,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? t('Profile', '个人资料') : name,
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$curriculum · ${t('Learning Space', '学习空间')}',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (hasCustomAvatar) ...[
                        const SizedBox(height: 4),
                        InkWell(
                          onTap: _resetAvatar,
                          child: Text(
                            t('Use Initials', '恢复首字母头像'),
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                LiquidPill(
                  capture: widget.capture,
                  onTap: widget.onOpenSettings,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Mark(Glyph.settings, size: 14, color: colors.onSurface),
                      const SizedBox(width: 6),
                      Text(t('Settings', '设置')),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            MacFormSection(
              title: t('Profile', '个人资料'),
              footer: t(
                'Your profile stays on this device.',
                '你的个人资料仅保存在此设备上。',
              ),
              children: [
                MacFormRow(
                  label: t('Name', '姓名'),
                  trailing: MacInlineTextField(
                    initialValue: name,
                    width: 240,
                    onSubmitted: (v) => widget.host.savePrefs({'name': v.trim()}),
                  ),
                ),
                MacFormRow(
                  label: t('Curriculum', '课程体系'),
                  trailing: MacInlinePicker<String>(
                    value: curriculum,
                    items: const [
                      ('IB', 'IB', null),
                      ('IGCSE', 'IGCSE', null),
                    ],
                    onChanged: (v) => widget.host.savePrefs({'curriculum': v}),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// MARK: - macOS Settings Window Modal & Body

class MacSettingsDialog extends StatefulWidget {
  final MacSettingsHost host;
  final int initialTab;

  const MacSettingsDialog({
    super.key,
    required this.host,
    this.initialTab = 0,
  });

  @override
  State<MacSettingsDialog> createState() => _MacSettingsDialogState();
}

class _MacSettingsDialogState extends State<MacSettingsDialog> {
  late int _tab = widget.initialTab.clamp(0, 7);

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final size = MediaQuery.sizeOf(context);
    final pad = size.width < 520 ? 16.0 : 32.0;
    final width = math.min(720.0, size.width - pad);
    final height = math.min(580.0, size.height - pad);
    String t(String en, String zh) => _tr(context, en, zh);

    final tabs = [
      (Glyph.profile, t('Account', '账户')),
      (Glyph.settings, t('General', '通用')),
      (Glyph.palette, t('Appearance', '外观')),
      (Glyph.tasks, t('Tasks', '任务')),
      (Glyph.drive, t('Data', '数据')),
      (Glyph.courses, 'ManageBac'),
      (Glyph.sparkles, 'Planora AI'),
      (Glyph.refresh, t('Software Update', '软件更新')),
    ];

    final rainyActive =
        RainyGlassState.fromPreferences(widget.host.db.preferences).isActiveToday;
    final headerBg = rainyActive
        ? (dark
            ? const Color(0xff1a202c).withValues(alpha: .64)
            : const Color(0xffeff3f5).withValues(alpha: .68))
        : (dark ? const Color(0xff232427) : const Color(0xffeaeaee));
    final bodyBg = rainyActive
        ? (dark
            ? const Color(0xff141923).withValues(alpha: .72)
            : const Color(0xfff4f7f8).withValues(alpha: .74))
        : (dark ? const Color(0xff1d1e20) : const Color(0xfff4f4f6));
    final divider = dark
        ? Colors.white.withValues(alpha: .08)
        : Colors.black.withValues(alpha: .09);

    final screenWidth = MediaQuery.sizeOf(context).width;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.all(screenWidth < 520 ? 8 : 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: rainyActive ? 22 : 0,
            sigmaY: rainyActive ? 22 : 0,
          ),
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: bodyBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: .16)
                    : Colors.black.withValues(alpha: .12),
                width: 0.9,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .48 : .18),
                  blurRadius: 28,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Container(
                  color: headerBg,
                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Center(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var i = 0; i < tabs.length; i++)
                                  _MacTabButton(
                                    icon: tabs[i].$1,
                                    label: tabs[i].$2,
                                    selected: _tab == i,
                                    onTap: () => setState(() => _tab = i),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: t('Close', '关闭'),
                        onPressed: () => Navigator.pop(context),
                        icon: Mark(Glyph.close, size: 14, color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Container(height: 0.8, color: divider),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.all(screenWidth < 520 ? 12 : 20),
                    child: MacSettingsBody(
                      host: widget.host,
                      tab: _tab,
                      onRefresh: () {
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// iPhone-aligned full-screen grouped inset Settings screen for straight-bar phones.
class IphoneMobileSettingsView extends StatefulWidget {
  final MacSettingsHost host;
  final int? initialTab;

  const IphoneMobileSettingsView({
    super.key,
    required this.host,
    this.initialTab,
  });

  @override
  State<IphoneMobileSettingsView> createState() =>
      _IphoneMobileSettingsViewState();
}

class _IphoneMobileSettingsViewState extends State<IphoneMobileSettingsView> {
  late int? _activeTab = widget.initialTab?.clamp(0, 7);

  @override
  Widget build(BuildContext context) {
    final db = widget.host.db;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final rainy = RainyGlassState.fromPreferences(db.preferences);
    final rainyActive = rainy.isActiveToday;
    String t(String en, String zh) => _tr(context, en, zh);

    final tabTitles = <int, String>{
      0: t('Account', '账户'),
      1: t('General', '通用'),
      2: t('Appearance', '外观与雨雾玻璃'),
      3: t('Tasks', '任务'),
      4: t('Data', '数据'),
      5: 'ManageBac',
      6: 'Planora AI',
      7: t('Software Update', '软件更新'),
    };

    final pageBg = rainyActive
        ? Colors.transparent
        : (dark ? const Color(0xff000000) : const Color(0xfff2f2f7));
    final navBg = rainyActive
        ? (dark
            ? const Color(0xff111622).withValues(alpha: .48)
            : Colors.white.withValues(alpha: .54))
        : (dark ? const Color(0xff111113) : const Color(0xfff9f9fb));

    Widget badge(Glyph glyph, Color bg) => Container(
          width: 29,
          height: 29,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(7),
          ),
          alignment: Alignment.center,
          child: Mark(glyph, size: 15, color: Colors.white),
        );

    Widget navRow({
      required Glyph icon,
      required Color badgeColor,
      required String label,
      String? detailText,
      required int tab,
    }) {
      return InkWell(
        onTap: () => setState(() => _activeTab = tab),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              badge(icon, badgeColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (detailText != null && detailText.isNotEmpty) ...[
                Text(
                  detailText,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Mark(Glyph.right, size: 13, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      );
    }

    final displayName = string(db.preferences, 'name').trim().isNotEmpty
        ? string(db.preferences, 'name').trim()
        : 'Planora Student';
    final curriculum = string(db.preferences, 'curriculum', 'IB').toUpperCase();
    final initialChar = displayName.substring(0, 1).toUpperCase();

    final rootBody = ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        MacFormSection(
          children: [
            InkWell(
              onTap: () => setState(() => _activeTab = 0),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: colors.primary,
                      child: Text(
                        initialChar,
                        style: TextStyle(
                          color: colors.onPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            t(
                              'ManageBac Account · $curriculum',
                              'ManageBac 账户与资料 · $curriculum',
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Mark(Glyph.right, size: 13, color: colors.onSurfaceVariant),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        MacFormSection(
          children: [
            navRow(
              icon: Glyph.settings,
              badgeColor: const Color(0xff8e8e93),
              label: t('General', '通用'),
              tab: 1,
            ),
            navRow(
              icon: Glyph.palette,
              badgeColor: const Color(0xff007aff),
              label: t('Appearance & Rainy Glass', '外观与雨雾玻璃'),
              detailText: rainyActive ? t('Rainy', '雨雾') : null,
              tab: 2,
            ),
            navRow(
              icon: Glyph.tasks,
              badgeColor: const Color(0xff34c759),
              label: t('Tasks & Deadlines', '任务与排序'),
              tab: 3,
            ),
            navRow(
              icon: Glyph.drive,
              badgeColor: const Color(0xffff9500),
              label: t('Data & Backups', '数据与备份'),
              tab: 4,
            ),
          ],
        ),
        const SizedBox(height: 18),
        MacFormSection(
          children: [
            navRow(
              icon: Glyph.courses,
              badgeColor: const Color(0xff5856d6),
              label: 'ManageBac',
              tab: 5,
            ),
            navRow(
              icon: Glyph.sparkles,
              badgeColor: const Color(0xffaf52de),
              label: 'Planora AI',
              tab: 6,
            ),
          ],
        ),
        const SizedBox(height: 18),
        MacFormSection(
          children: [
            navRow(
              icon: Glyph.refresh,
              badgeColor: const Color(0xff0a84ff),
              label: t('Software Update', '软件更新'),
              detailText: 'v$kWindowsAppVersion',
              tab: 7,
            ),
          ],
        ),
      ],
    );

    final detailBody = _activeTab == null
        ? null
        : SingleChildScrollView(
            key: ValueKey(_activeTab),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
            child: MacSettingsBody(
              host: widget.host,
              tab: _activeTab!,
              onRefresh: () {
                if (mounted) setState(() {});
              },
            ),
          );

    return PopScope(
      canPop: _activeTab == null || widget.initialTab != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _activeTab != null) {
          setState(() => _activeTab = null);
        }
      },
      child: Scaffold(
        backgroundColor: pageBg,
        body: Stack(
          children: [
            if (rainyActive)
              Positioned.fill(
                child: RainyFogBackdrop(intensity: rainy.effectiveIntensity),
              ),
            Column(
              children: [
                ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(
                      sigmaX: rainyActive ? 20 : 0,
                      sigmaY: rainyActive ? 20 : 0,
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: navBg,
                        border: Border(
                          bottom: BorderSide(
                            color: dark
                                ? Colors.white.withValues(alpha: .10)
                                : Colors.black.withValues(alpha: .08),
                            width: 0.6,
                          ),
                        ),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: SizedBox(
                          height: 48,
                          child: Row(
                            children: [
                              SizedBox(
                                width: 92,
                                child: _activeTab != null
                                    ? TextButton.icon(
                                        onPressed: () =>
                                            setState(() => _activeTab = null),
                                        icon: Mark(
                                          Glyph.left,
                                          size: 14,
                                          color: colors.primary,
                                        ),
                                        label: Text(
                                          t('Settings', '设置'),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      )
                                    : null,
                              ),
                              Expanded(
                                child: Text(
                                  _activeTab == null
                                      ? t('Settings', '设置')
                                      : (tabTitles[_activeTab!] ??
                                            t('Settings', '设置')),
                                  textAlign: TextAlign.center,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 92,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    onPressed: () => Navigator.pop(context),
                                    child: Text(
                                      t('Done', '完成'),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: detailBody ?? rootBody,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MacTabButton extends StatelessWidget {
  final Glyph icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _MacTabButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(9),
        child: Container(
          constraints: const BoxConstraints(minWidth: 54),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            color: selected
                ? (dark
                      ? Colors.white.withValues(alpha: .11)
                      : Colors.black.withValues(alpha: .075))
                : Colors.transparent,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Mark(
                icon,
                size: 18,
                color: selected ? colors.primary : colors.onSurfaceVariant,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? colors.onSurface : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Complete 8-tab settings content matching macOS `MacSettingsView`,
/// `IntelligenceSettingsView`, and `MacSoftwareUpdateSettings`.
class MacSettingsBody extends StatelessWidget {
  final MacSettingsHost host;
  final int tab;
  final VoidCallback onRefresh;

  const MacSettingsBody({
    super.key,
    required this.host,
    required this.tab,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final db = host.db;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    String t(String en, String zh) => _tr(context, en, zh);

    Future<void> updatePrefs(RecordData patch) async {
      await host.savePrefs(patch);
      onRefresh();
    }

    switch (tab) {
      case 0: // Account
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MacFormSection(
              title: t('Profile', '个人资料'),
              children: [
                MacFormRow(
                  label: t('Name', '姓名'),
                  trailing: MacInlineTextField(
                    initialValue: string(db.preferences, 'name'),
                    placeholder: t('Display Name', '显示名称'),
                    onSubmitted: (v) => updatePrefs({'name': v.trim()}),
                  ),
                ),
                MacFormRow(
                  label: t('Curriculum', '课程体系'),
                  trailing: MacInlinePicker<String>(
                    value: string(db.preferences, 'curriculum', 'IB').toUpperCase(),
                    items: const [
                      ('IB', 'IB', null),
                      ('IGCSE', 'IGCSE', null),
                    ],
                    onChanged: (v) => updatePrefs({'curriculum': v}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              title: t('Agreements', '协议'),
              children: [
                MacFormRow(
                  icon: Glyph.shield,
                  label: t('Privacy Policy', '隐私政策'),
                  trailing: Mark(
                    Glyph.right,
                    size: 13,
                    color: colors.onSurfaceVariant,
                  ),
                  onTap: () => unawaited(host.onShowAgreement(privacy: true)),
                ),
                MacFormRow(
                  icon: Glyph.book,
                  label: t('User Agreement', '用户协议'),
                  trailing: Mark(
                    Glyph.right,
                    size: 13,
                    color: colors.onSurfaceVariant,
                  ),
                  onTap: () => unawaited(host.onShowAgreement(privacy: false)),
                ),
              ],
            ),
          ],
        );

      case 1: // General
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MacFormSection(
              title: t('About', '关于'),
              children: [
                MacFormRow(
                  label: t('App', '应用'),
                  trailing: Text(
                    'Planora',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
                MacFormRow(
                  label: t('Version', '版本'),
                  trailing: Text(
                    '$kWindowsAppVersion ($kWindowsBuildNumber)',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              title: t('General', '通用'),
              children: [
                MacFormRow(
                  label: t('Language', '语言'),
                  trailing: MacInlinePicker<String>(
                    value: db.language,
                    items: [
                      (
                        'system',
                        (Platform.isAndroid || Platform.isIOS)
                            ? t('Follow System', '跟随系统')
                            : t('Follow Windows', '跟随 Windows'),
                        null,
                      ),
                      ('en', 'English', null),
                      ('zh', '简体中文', null),
                    ],
                    onChanged: (v) => updatePrefs({'language': v}),
                  ),
                ),
                if (!Platform.isAndroid && !Platform.isIOS)
                  MacFormRow(
                    label: t('When Closing the Main Window', '关闭主窗口'),
                    trailing: MacInlinePicker<String>(
                      value: string(db.preferences, 'closeBehavior', 'ask'),
                      items: [
                        ('ask', t('Ask Every Time', '每次询问'), null),
                        ('tray', t('Minimize to Tray', '最小化到托盘'), null),
                        ('quit', t('Quit Planora', '退出 Planora'), null),
                      ],
                      onChanged: (v) => updatePrefs({'closeBehavior': v}),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              title: t('Import Recovery', '导入恢复'),
              footer: t(
                'Planora saves a snapshot before every backup import so you can restore anytime.',
                '每次导入备份前都会自动保存恢复快照，可随时一键撤回。',
              ),
              children: [
                MacFormRow(
                  label: db.hasImportRecovery
                      ? t('Recovery Snapshot Available', '存在可还原的导入前快照')
                      : t('No Import Snapshot Yet', '暂无导入前恢复快照'),
                  trailing: TextButton(
                    onPressed: db.hasImportRecovery
                        ? () async {
                            await host.onRestoreRecovery();
                            onRefresh();
                          }
                        : null,
                    child: Text(t('Restore', '恢复自动备份')),
                  ),
                ),
              ],
            ),
          ],
        );

      case 2: // Appearance
        final selectedAccent = string(db.preferences, 'accent', 'ocean');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MacFormSection(
              title: t('Display Mode', '显示模式'),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Center(
                    child: LiquidSegmentedControl<String>(
                      value: db.theme,
                      values: const ['system', 'light', 'dark'],
                      label: (v) => switch (v) {
                        'light' => t('Light', '浅色'),
                        'dark' => t('Dark', '深色'),
                        _ => t('System', '跟随系统'),
                      },
                      onChanged: (v) => updatePrefs({'theme': v}),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              title: t('Accent Color', '强调色'),
              children: [
                MacFormRow(
                  label: t('Accent Color', '强调色'),
                  trailing: MacInlinePicker<String>(
                    value: selectedAccent,
                    items: [
                      ('ocean', t('Ocean Blue', '海蓝'), host.accentColorFor('ocean', dark)),
                      ('emerald', t('Emerald', '翠绿'), host.accentColorFor('emerald', dark)),
                      ('amber', t('Amber', '琥珀'), host.accentColorFor('amber', dark)),
                      ('indigo', t('Indigo', '靛蓝'), host.accentColorFor('indigo', dark)),
                      ('coral', t('Coral', '珊瑚'), host.accentColorFor('coral', dark)),
                      ('graphite', t('Graphite', '石墨'), host.accentColorFor('graphite', dark)),
                    ],
                    onChanged: (v) => updatePrefs({'accent': v}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              title: (Platform.isAndroid || Platform.isIOS)
                  ? t('Liquid Glass Material', '液态玻璃材质')
                  : t('Visual Material (Windows & Android)', '视觉材质（Windows 与 Android）'),
              footer: t(
                'Refractive translucent Liquid Glass surfaces with blur and specular highlights. Turn off for crisp opaque flat surfaces.',
                '为卡片、分段控制器与底栏启用带模糊和镜面高光的液态玻璃材质；关闭后切换为简洁纯色平面样式。',
              ),
              children: [
                MacFormRow(
                  label: t('Liquid Glass', '液态玻璃'),
                  trailing: Switch(
                    value: db.preferences['liquidGlass'] != false,
                    onChanged: (v) => updatePrefs({'liquidGlass': v}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Builder(
              builder: (context) {
                final rainy = RainyGlassState.fromPreferences(db.preferences);
                final intensityLabel = switch (rainy.effectiveIntensity) {
                  RainIntensity.light => t('Light Rain', '小雨'),
                  RainIntensity.moderate => t('Moderate Rain', '中雨'),
                  RainIntensity.heavy => t('Heavy Rain', '大雨'),
                };
                final rainyFooter = switch (rainy.mode) {
                  RainyGlassMode.off => t(
                    'Rainy fog glass is turned off.',
                    '已手动关闭雨雾玻璃外观。',
                  ),
                  RainyGlassMode.alwaysOn => t(
                    'Manually enabled · $intensityLabel.',
                    '已手动启用 · 当前雨量：$intensityLabel。',
                  ),
                  RainyGlassMode.auto => rainy.isActiveToday
                      ? t(
                          'Active today from low grade (${rainy.autoTriggeredSubject} ${rainy.autoTriggeredScore}) · $intensityLabel.',
                          '今日因新增低分自动开启（${rainy.autoTriggeredSubject} ${rainy.autoTriggeredScore}）· 雨量：$intensityLabel。',
                        )
                      : t(
                          'Standby: activates for the day when a new grade <= 4 is synced (1-2 forces heavy rain). Available manually anytime.',
                          '待命中：检测到科目新增 ≤4 分时将在当日开启（1-2 分为大雨），无低分用户也可随时手动启用。',
                        ),
                };
                return MacFormSection(
                  title: t('Rainy Fog Glass', '雨雾玻璃外观'),
                  footer: rainyFooter,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Center(
                        child: LiquidSegmentedControl<String>(
                          value: rainy.mode.wire,
                          values: const ['auto', 'alwaysOn', 'off'],
                          label: (v) => switch (v) {
                            'alwaysOn' => t('On', '开启'),
                            'off' => t('Off', '关闭'),
                            _ => t('Auto', '自动'),
                          },
                          onChanged: (v) => updatePrefs({'rainyGlassMode': v}),
                        ),
                      ),
                    ),
                    MacFormRow(
                      label: t('Rain Intensity', '雨量大小'),
                      trailing: MacInlinePicker<String>(
                        value: rainy.intensityPreference.wire,
                        items: [
                          ('auto', t('Auto / Random', '自动/随机'), colors.primary),
                          ('light', t('Light', '小雨'), const Color(0xff5b9bd5)),
                          ('moderate', t('Moderate', '中雨'), const Color(0xff2f6fed)),
                          ('heavy', t('Heavy', '大雨'), const Color(0xff1e40af)),
                        ],
                        onChanged: (v) =>
                            updatePrefs({'rainyIntensityPref': v}),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            MacFormSection(
              children: [
                MacFormRow(
                  icon: Glyph.refresh,
                  iconColor: colors.primary,
                  label: t('Reset Appearance', '重置外观'),
                  trailing: const SizedBox.shrink(),
                  onTap: () => updatePrefs({
                    'theme': 'system',
                    'accent': 'ocean',
                    'liquidGlass': true,
                    'rainyGlassMode': 'auto',
                    'rainyIntensityPref': 'auto',
                  }),
                ),
              ],
            ),
          ],
        );

      case 3: // Tasks
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MacFormSection(
              title: t('Task Display', '任务显示'),
              children: [
                MacFormRow(
                  label: t('Density', '密度'),
                  trailing: MacInlinePicker<String>(
                    value: string(db.preferences, 'taskDensity', 'standard'),
                    items: [
                      ('standard', t('Standard', '标准'), null),
                      ('compact', t('Compact', '紧凑'), null),
                    ],
                    onChanged: (v) => updatePrefs({'taskDensity': v}),
                  ),
                ),
                MacFormRow(
                  label: t('Sort', '排序'),
                  trailing: MacInlinePicker<String>(
                    value: string(db.preferences, 'taskSortOrder', 'urgency'),
                    items: [
                      ('urgency', t('Urgency', '紧迫度'), null),
                      ('deadline', t('Deadline', '截止日期'), null),
                      ('planned', t('Planned Date', '计划日期'), null),
                      ('created', t('Created Date', '创建时间'), null),
                    ],
                    onChanged: (v) => updatePrefs({'taskSortOrder': v}),
                  ),
                ),
                MacToggleRow(
                  label: t('Show Completed Tasks', '显示已完成任务'),
                  value: db.preferences['showsCompletedTasks'] != false,
                  onChanged: (v) => updatePrefs({'showsCompletedTasks': v}),
                ),
                MacToggleRow(
                  label: t('Show Progress Percentage', '显示进度百分比'),
                  value: db.preferences['showsProgressPercentage'] != false,
                  onChanged: (v) => updatePrefs({'showsProgressPercentage': v}),
                ),
                MacToggleRow(
                  label: t('Show Task Notes', '显示任务备注'),
                  value: db.preferences['showsNotes'] != false,
                  onChanged: (v) => updatePrefs({'showsNotes': v}),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              children: [
                MacFormRow(
                  icon: Glyph.refresh,
                  label: t('Reset Task Display', '重置任务显示'),
                  trailing: const SizedBox.shrink(),
                  onTap: () => updatePrefs({
                    'taskDensity': 'standard',
                    'taskSortOrder': 'urgency',
                    'showsCompletedTasks': true,
                    'showsProgressPercentage': true,
                    'showsNotes': true,
                  }),
                ),
              ],
            ),
          ],
        );

      case 4: // Data
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MacFormSection(
              title: t('Task Storage', '任务存储'),
              footer: t(
                'Backups stay under your control and are saved only where you choose.',
                '备份完全由你掌控，仅保存在你选择的位置。',
              ),
              children: [
                MacFormRow(
                  label: t('Tasks', '任务'),
                  trailing: Text(
                    '${db.tasks.length} ${t('tasks', '项任务')}',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
                MacFormRow(
                  icon: Glyph.share,
                  label: t('Export Backup', '导出备份'),
                  trailing: Mark(
                    Glyph.right,
                    size: 13,
                    color: colors.onSurfaceVariant,
                  ),
                  onTap: () => unawaited(host.onExportBackup()),
                ),
                MacFormRow(
                  icon: Glyph.download,
                  label: t('Import Backup', '导入备份'),
                  trailing: Mark(
                    Glyph.right,
                    size: 13,
                    color: colors.onSurfaceVariant,
                  ),
                  onTap: () => unawaited(host.onImportBackup()),
                ),
                if (db.hasImportRecovery)
                  MacFormRow(
                    icon: Glyph.refresh,
                    label: t('Restore Automatic Backup', '恢复自动备份'),
                    trailing: Mark(
                      Glyph.right,
                      size: 13,
                      color: colors.onSurfaceVariant,
                    ),
                    onTap: () => unawaited(host.onRestoreRecovery()),
                  ),
              ],
            ),
          ],
        );

      case 5: // ManageBac
        final school = string(db.preferences, 'manageBacSchool');
        final lastSync = string(db.preferences, 'manageBacLastSync');
        final courseCount = (db.preferences['manageBacCourseCount'] as num?)?.toInt() ?? 0;
        final taskCount = (db.preferences['manageBacTaskCount'] as num?)?.toInt() ?? 0;
        return MacFormSection(
          title: t('Connection', '连接'),
          footer: t(
            'Opens ManageBac official sign-in directly or runs silent background sync when already connected.',
            '直接通过 ManageBac 官方统一登录；已连接后日常同步自动静默完成，可随时在「课程」右上角同步。',
          ),
          children: [
            MacFormRow(
              label: t('Status', '状态'),
              trailing: Text(
                school.isEmpty
                    ? t('Not Connected', '未连接')
                    : t('Connected', '已连接'),
                style: TextStyle(
                  color: school.isEmpty
                      ? colors.onSurfaceVariant
                      : const Color(0xff28a745),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (school.isNotEmpty)
              MacFormRow(
                label: t('School', '学校'),
                trailing: Text(
                  school,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
            if (lastSync.isNotEmpty)
              MacFormRow(
                label: t('Last Sync', '上次同步'),
                trailing: Text(
                  '$lastSync ($courseCount ${t("courses", "课程")} · $taskCount ${t("tasks", "任务")})',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
            MacFormRow(
              icon: Glyph.refresh,
              label: school.isEmpty
                  ? t('Connect ManageBac Account…', '登录并连接 ManageBac…')
                  : t('Sync Mode & Connection…', '管理同步模式与连接…'),
              trailing: Mark(
                Glyph.right,
                size: 13,
                color: colors.onSurfaceVariant,
              ),
              onTap: () => unawaited(host.onSyncManageBac()),
            ),
          ],
        );

      case 6: // Planora AI
        final proxyMode = string(db.preferences, 'downloadProxyMode', 'automatic');
        final customProxy = string(db.preferences, 'downloadCustomProxyUrl');
        final route = detectActiveProxyRoute(
          mode: proxyMode,
          customUrl: customProxy,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MacFormSection(
              title: t('Task Priority', '任务优先级'),
              children: [
                MacFormRow(
                  label: t('Priority Mode', '优先级模式'),
                  trailing: MacInlinePicker<String>(
                    value: string(db.preferences, 'priorityMode', 'automatic'),
                    items: [
                      ('automatic', t('Automatic', '自动'), null),
                      ('manual', t('Manual', '手动'), null),
                    ],
                    onChanged: (v) => updatePrefs({'priorityMode': v}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              title: t('External & Custom Model APIs', '外部模型 API 导入（DeepSeek · GPT 等）'),
              footer: t(
                'When an external model is selected, your messages and included task context are sent to that provider.',
                '选择外部模型后，消息及随附的任务上下文将发送给该服务商。',
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: ProviderForm(
                    host.aiData,
                    onSaved: () {
                      host.onChanged();
                      onRefresh();
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              title: (Platform.isAndroid || Platform.isIOS)
                  ? t('Local Model Settings', '本机模型设置')
                  : t('Installed on This PC', '此 Windows 设备上的离线模型'),
              children: [
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: LocalAiSettingsPanel(
                    manager: host.localAi,
                    aiData: host.aiData,
                    onChanged: () {
                      host.onChanged();
                      onRefresh();
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              title: t('Privacy & Network', '隐私与网络'),
              children: [
                MacFormRow(
                  icon: Glyph.lock,
                  label: t('AI Processing', 'AI 处理'),
                  trailing: Text(
                    t('On This Device', '仅在此设备上'),
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
                MacFormRow(
                  icon: Glyph.globe,
                  label: t('Download Route', '下载代理'),
                  trailing: Text(
                    route == 'direct' ? t('Direct', '直连') : route,
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              title: t('Web Search (Optional)', '联网搜索（可选）'),
              footer: t(
                'Bing China and Baidu Baike connect directly in mainland China; Google, Wikipedia, and global Bing automatically adapt to your system or Clash/Stash proxy.',
                '必应中国与百度百科支持国内直连；Google、维基百科与国际必应自动适配系统及 Clash / Stash 代理。联网搜索默认关闭，仅发送脱敏查询词。',
              ),
              children: [
                MacFormRow(
                  icon: Glyph.globe,
                  label: t('Built-in Search Sources', '内置免密钥检索源'),
                  trailing: Text(
                    t('Bing · Baidu · Google · Wiki', '必应 · 百度百科 · Google · 维基 · OpenAlex'),
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: WebSearchKeysForm(db),
                ),
              ],
            ),
          ],
        );

      default: // 7: Software Update
        final autoCheck = db.preferences['autoCheckUpdates'] != false;
        final autoDownload = db.preferences['autoDownloadUpdates'] == true;
        final parallel = db.preferences['parallelDownloads'] != false;
        final rawConn = db.preferences['downloadConnections'];
        final connections = rawConn is num
            ? rawConn.toInt().clamp(1, 8)
            : 6;
        final proxyMode = string(db.preferences, 'downloadProxyMode', 'automatic');
        final customProxy = string(db.preferences, 'downloadCustomProxyUrl');
        final route = detectActiveProxyRoute(
          mode: proxyMode,
          customUrl: customProxy,
        );
        final lastCheck = string(db.preferences, 'lastUpdateCheck');

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MacFormSection(
              title: t('Software Update', '软件更新'),
              children: [
                MacFormRow(
                  label: t('Version', '版本'),
                  trailing: Text(
                    '$kWindowsAppVersion ($kWindowsBuildNumber)',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
                if (lastCheck.isNotEmpty)
                  MacFormRow(
                    label: t('Last Checked', '上次检查'),
                    trailing: Text(
                      lastCheck,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ),
                MacFormRow(
                  icon: Glyph.refresh,
                  label: t('Check for Updates…', '检查更新…'),
                  trailing: Mark(
                    Glyph.right,
                    size: 13,
                    color: colors.onSurfaceVariant,
                  ),
                  onTap: () => unawaited(host.onCheckUpdate()),
                ),
                MacFormRow(
                  icon: Glyph.sparkles,
                  label: t(
                    "View What's New ($kWindowsAppVersion)",
                    '查看 $kWindowsAppVersion 更新日志',
                  ),
                  trailing: Mark(
                    Glyph.right,
                    size: 13,
                    color: colors.onSurfaceVariant,
                  ),
                  onTap: () => unawaited(host.onShowWhatsNew()),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              children: [
                MacToggleRow(
                  label: t('Automatically Check for Updates', '自动检查更新'),
                  value: autoCheck,
                  onChanged: (v) => updatePrefs({'autoCheckUpdates': v}),
                ),
                MacToggleRow(
                  label: t('Download Updates Automatically', '自动下载更新'),
                  value: autoDownload,
                  enabled: autoCheck,
                  onChanged: (v) => updatePrefs({'autoDownloadUpdates': v}),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MacFormSection(
              title: t('Downloads & Proxy', '下载与代理加速'),
              footer: !parallel
                  ? t(
                      'Downloads may take longer with one connection. For faster downloads, keep parallel downloads on.',
                      '关闭后将使用单连接下载，下载时间可能更长。建议保持开启。',
                    )
                  : null,
              children: [
                MacToggleRow(
                  label: t('Parallel Downloads', '多线程分段加速'),
                  value: parallel,
                  onChanged: (v) => updatePrefs({'parallelDownloads': v}),
                ),
                MacFormRow(
                  label: t('Maximum Parallel Connections', '最大并行连接数'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$connections',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: parallel && connections > 1
                            ? () => updatePrefs({
                                'downloadConnections': connections - 1,
                              })
                            : null,
                        icon: const Text(
                          '−',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: parallel && connections < 8
                            ? () => updatePrefs({
                                'downloadConnections': connections + 1,
                              })
                            : null,
                        icon: const Mark(Glyph.plus, size: 14),
                      ),
                    ],
                  ),
                ),
                MacFormRow(
                  label: t('Proxy Mode', '代理模式'),
                  trailing: MacInlinePicker<String>(
                    value: proxyMode,
                    items: [
                      (
                        'automatic',
                        t('Automatic (System / Clash)', '自动适配（系统 / Clash）'),
                        null,
                      ),
                      ('direct', t('Direct (No Proxy)', '直连（不使用代理）'), null),
                      ('custom', t('Custom Proxy', '自定义代理'), null),
                    ],
                    onChanged: (v) => updatePrefs({'downloadProxyMode': v}),
                  ),
                ),
                if (proxyMode == 'custom')
                  MacFormRow(
                    label: t('Proxy URL', '代理地址'),
                    trailing: MacInlineTextField(
                      initialValue: customProxy,
                      placeholder: 'http://127.0.0.1:7890',
                      width: 240,
                      onSubmitted: (v) =>
                          updatePrefs({'downloadCustomProxyUrl': v.trim()}),
                    ),
                  ),
                MacFormRow(
                  label: t('Detected Route', '当前生效路由'),
                  trailing: Text(
                    route == 'direct' ? t('Direct', '直连') : route,
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ],
        );
    }
  }
}
