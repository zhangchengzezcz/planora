import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'glyphs.dart';
import 'local_ai.dart';
import 'workspace.dart';

const kWindowsAppVersion = '2.6.0';
const kWindowsBuildNumber = 72;
const kWindowsReleaseRepo = 'zhangchengzezcz/planora';

class WindowsUpdateRelease {
  final String version;
  final String tagName;
  final String releaseNotes;
  final String installerUrl;
  final String installerName;
  final int installerSize;
  final String? htmlUrl;

  const WindowsUpdateRelease({
    required this.version,
    required this.tagName,
    required this.releaseNotes,
    required this.installerUrl,
    required this.installerName,
    required this.installerSize,
    this.htmlUrl,
  });
}

class WindowsUpdateCheckResult {
  final bool hasUpdate;
  final String currentVersion;
  final WindowsUpdateRelease? release;
  final String? error;

  const WindowsUpdateCheckResult({
    required this.hasUpdate,
    required this.currentVersion,
    this.release,
    this.error,
  });
}

class WindowsUpdateService {
  static final _windowsTagPrefix = RegExp(
    r'^(?:windows|win)[-_]?v?',
    caseSensitive: false,
  );
  static final _androidTagPrefix = RegExp(
    r'^android[-_]?v?',
    caseSensitive: false,
  );
  static final _leadingV = RegExp(r'^v', caseSensitive: false);
  static final _x64Pattern = RegExp(
    r'Planora-.*Windows-x64-Setup\.exe$',
    caseSensitive: false,
  );
  static final _arm64Pattern = RegExp(
    r'Planora-.*Windows-arm64-Setup\.exe$',
    caseSensitive: false,
  );
  static final _anyWindowsExe = RegExp(
    r'Windows.*Setup\.exe$|\.exe$',
    caseSensitive: false,
  );
  static final _androidApkPattern = RegExp(
    r'Planora-.*Android.*\.apk$|\.apk$',
    caseSensitive: false,
  );
  static final _verInFilename = RegExp(r'(\d+\.\d+(?:\.\d+)?)');
  static const MethodChannel _androidChannel = MethodChannel('planora/android');

  static bool get _isArm64Host {
    final arch =
        (Platform.environment['PROCESSOR_ARCHITECTURE'] ?? '').toLowerCase();
    final wow =
        (Platform.environment['PROCESSOR_ARCHITEW6432'] ?? '').toLowerCase();
    return arch.contains('arm64') || wow.contains('arm64');
  }

  /// Extracts strictly Windows-specific releases from GitHub Releases JSON,
  /// ignoring macOS-only `.dmg` / Apple releases so Windows updates stay independent.
  static WindowsUpdateRelease? parseWindowsRelease(
    List<RecordData> releases, {
    bool? preferArm64,
  }) {
    final isArm64 = preferArm64 ?? _isArm64Host;
    final preferredPattern = isArm64 ? _arm64Pattern : _x64Pattern;
    final secondaryPattern = isArm64 ? _x64Pattern : _arm64Pattern;
    WindowsUpdateRelease? best;
    for (final rel in releases) {
      if (rel['draft'] == true) continue;
      final tag = string(rel, 'tag_name').trim();
      final assetsRaw = rel['assets'];
      final assets = assetsRaw is List
          ? assetsRaw.whereType<Map>().map(Map<String, dynamic>.from).toList()
          : const <RecordData>[];

      RecordData? winAsset;
      for (final pattern in [preferredPattern, secondaryPattern]) {
        for (final a in assets) {
          final name = string(a, 'name');
          if (pattern.hasMatch(name)) {
            winAsset = a;
            break;
          }
        }
        if (winAsset != null) break;
      }
      if (winAsset == null) {
        for (final a in assets) {
          final name = string(a, 'name');
          if (_anyWindowsExe.hasMatch(name) &&
              !name.toLowerCase().endsWith('.dmg')) {
            winAsset = a;
            break;
          }
        }
      }

      final isExplicitWindowsTag = _windowsTagPrefix.hasMatch(tag);
      // Skip macOS/iOS-only releases that carry no Windows installer and no Windows tag.
      if (winAsset == null && !isExplicitWindowsTag) continue;
      if (winAsset == null) continue;

      final cleanedTag = tag
          .replaceFirst(_windowsTagPrefix, '')
          .replaceFirst(_leadingV, '')
          .split('-')
          .first
          .trim();
      final assetName = string(winAsset, 'name');
      final fileMatch = _verInFilename.firstMatch(assetName);
      final version = cleanedTag.isNotEmpty && _verInFilename.hasMatch(cleanedTag)
          ? _verInFilename.firstMatch(cleanedTag)!.group(1)!
          : (fileMatch?.group(1) ?? '');
      if (version.isEmpty) continue;

      final candidate = WindowsUpdateRelease(
        version: version,
        tagName: tag,
        releaseNotes: string(rel, 'body'),
        installerUrl: string(winAsset, 'browser_download_url'),
        installerName: assetName,
        installerSize: (winAsset['size'] as num?)?.toInt() ?? 0,
        htmlUrl: string(rel, 'html_url').isEmpty ? null : string(rel, 'html_url'),
      );

      if (best == null || isNewerVersion(candidate.version, best.version)) {
        best = candidate;
      }
    }
    return best;
  }

  /// Extracts strictly Android APK releases from GitHub Releases JSON,
  /// ignoring Windows `.exe` and macOS `.dmg` builds.
  static WindowsUpdateRelease? parseAndroidRelease(List<RecordData> releases) {
    WindowsUpdateRelease? best;
    for (final rel in releases) {
      if (rel['draft'] == true) continue;
      final tag = string(rel, 'tag_name').trim();
      final assetsRaw = rel['assets'];
      final assets = assetsRaw is List
          ? assetsRaw.whereType<Map>().map(Map<String, dynamic>.from).toList()
          : const <RecordData>[];

      RecordData? apkAsset;
      for (final a in assets) {
        final name = string(a, 'name');
        if (_androidApkPattern.hasMatch(name)) {
          apkAsset = a;
          break;
        }
      }
      if (apkAsset == null) continue;

      final cleanedTag = tag
          .replaceFirst(_androidTagPrefix, '')
          .replaceFirst(_leadingV, '')
          .split('-')
          .first
          .trim();
      final assetName = string(apkAsset, 'name');
      final fileMatch = _verInFilename.firstMatch(assetName);
      final version = cleanedTag.isNotEmpty && _verInFilename.hasMatch(cleanedTag)
          ? _verInFilename.firstMatch(cleanedTag)!.group(1)!
          : (fileMatch?.group(1) ?? '');
      if (version.isEmpty) continue;

      final candidate = WindowsUpdateRelease(
        version: version,
        tagName: tag,
        releaseNotes: string(rel, 'body'),
        installerUrl: string(apkAsset, 'browser_download_url'),
        installerName: assetName,
        installerSize: (apkAsset['size'] as num?)?.toInt() ?? 0,
        htmlUrl: string(rel, 'html_url').isEmpty ? null : string(rel, 'html_url'),
      );

      if (best == null || isNewerVersion(candidate.version, best.version)) {
        best = candidate;
      }
    }
    return best;
  }

  static Future<bool> launchAndroidDownloadUrl(String url) async {
    try {
      final ok = await _androidChannel.invokeMethod<bool>(
        'openUrl',
        {'url': url},
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  static bool isNewerVersion(String remote, String current) {
    List<int> parse(String v) => v
        .split('+')
        .first
        .split('.')
        .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final a = parse(remote);
    final b = parse(current);
    final len = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < len; i++) {
      final av = i < a.length ? a[i] : 0;
      final bv = i < b.length ? b[i] : 0;
      if (av != bv) return av > bv;
    }
    return false;
  }

  static void _configureProxy(
    HttpClient client, {
    required String proxyMode,
    String customProxyUrl = '',
  }) {
    if (proxyMode == 'direct') {
      client.findProxy = (_) => 'DIRECT';
      return;
    }
    if (proxyMode == 'custom') {
      final parsed = Uri.tryParse(customProxyUrl.trim());
      if (parsed != null && parsed.host.isNotEmpty) {
        final port = parsed.hasPort ? parsed.port : 7890;
        client.findProxy = (_) => 'PROXY ${parsed.host}:$port; DIRECT';
        return;
      }
    }
    final env = Platform.environment;
    for (final key in [
      'HTTPS_PROXY',
      'https_proxy',
      'HTTP_PROXY',
      'http_proxy',
    ]) {
      final raw = (env[key] ?? '').trim();
      final parsed = Uri.tryParse(raw);
      if (parsed != null && parsed.host.isNotEmpty && parsed.hasPort) {
        client.findProxy = (_) => 'PROXY ${parsed.host}:${parsed.port}; DIRECT';
        return;
      }
    }
  }

  static Future<WindowsUpdateCheckResult> checkForUpdate({
    String proxyMode = 'automatic',
    String customProxyUrl = '',
    bool? forAndroid,
  }) async {
    final isAndroidTarget = forAndroid ?? Platform.isAndroid;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    _configureProxy(client, proxyMode: proxyMode, customProxyUrl: customProxyUrl);
    try {
      final req = await client.getUrl(
        Uri.parse('https://api.github.com/repos/$kWindowsReleaseRepo/releases?per_page=15'),
      );
      req.headers.set('Accept', 'application/vnd.github+json');
      req.headers.set(
        'User-Agent',
        isAndroidTarget
            ? 'Planora-Android/$kWindowsAppVersion'
            : 'Planora-Windows/$kWindowsAppVersion',
      );
      final res = await req.close();
      final body = await utf8.decodeStream(res);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return const WindowsUpdateCheckResult(
          hasUpdate: false,
          currentVersion: kWindowsAppVersion,
          error: 'GitHub Releases API unreachable.',
        );
      }
      final list = (jsonDecode(body) as List)
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();
      final release = isAndroidTarget
          ? parseAndroidRelease(list)
          : parseWindowsRelease(list);
      if (release == null) {
        return const WindowsUpdateCheckResult(
          hasUpdate: false,
          currentVersion: kWindowsAppVersion,
        );
      }
      return WindowsUpdateCheckResult(
        hasUpdate: isNewerVersion(release.version, kWindowsAppVersion),
        currentVersion: kWindowsAppVersion,
        release: release,
      );
    } catch (e) {
      return WindowsUpdateCheckResult(
        hasUpdate: false,
        currentVersion: kWindowsAppVersion,
        error: e.toString(),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<File> downloadAndVerifyInstaller(
    WindowsUpdateRelease release, {
    String proxyMode = 'automatic',
    String customProxyUrl = '',
    void Function(double progress, String label)? onProgress,
  }) async {
    final dir = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}Planora-Update',
    );
    await dir.create(recursive: true);
    final safeName = release.installerName.replaceAll(
      RegExp(r'[^a-zA-Z0-9._-]'),
      '_',
    );
    final target = File('${dir.path}${Platform.pathSeparator}$safeName');
    final temp = File('${target.path}.part');

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    _configureProxy(client, proxyMode: proxyMode, customProxyUrl: customProxyUrl);
    try {
      final req = await client.getUrl(Uri.parse(release.installerUrl));
      req.headers.set('User-Agent', 'Planora-Windows/$kWindowsAppVersion');
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException('HTTP ${res.statusCode} downloading installer.');
      }
      final total = res.contentLength > 0 ? res.contentLength : release.installerSize;
      final sink = temp.openWrite();
      var received = 0;
      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0 && onProgress != null) {
          final pct = (received / total).clamp(0.0, 1.0);
          final mbDone = (received / 1048576).toStringAsFixed(1);
          final mbTotal = (total / 1048576).toStringAsFixed(1);
          onProgress(pct, '$mbDone MB / $mbTotal MB');
        }
      }
      await sink.close();
      await sha256File(temp);
      if (await target.exists()) await target.delete();
      await temp.rename(target.path);
      return target;
    } finally {
      client.close(force: true);
    }
  }

  static Future<void> launchInstaller(File installer) async {
    await Process.start(
      installer.path,
      const [],
      mode: ProcessStartMode.detached,
    );
  }
}

class WindowsUpdateDialog extends StatefulWidget {
  final Workspace db;
  final WindowsUpdateCheckResult initialResult;

  const WindowsUpdateDialog({
    super.key,
    required this.db,
    required this.initialResult,
  });

  @override
  State<WindowsUpdateDialog> createState() => _WindowsUpdateDialogState();
}

class _WindowsUpdateDialogState extends State<WindowsUpdateDialog> {
  bool downloading = false;
  double progress = 0;
  String transferLabel = '';
  String? error;

  String _t(String en, String zh) =>
      Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

  Future<void> _install(WindowsUpdateRelease release) async {
    if (downloading) return;
    if (Platform.isAndroid) {
      final opened = await WindowsUpdateService.launchAndroidDownloadUrl(
        release.installerUrl,
      );
      if (!mounted) return;
      if (opened) {
        Navigator.pop(context);
      } else {
        setState(() {
          error = _t(
            'Unable to open installer link. Visit: ${release.installerUrl}',
            '无法拉起浏览器下载，请手动打开：${release.installerUrl}',
          );
        });
      }
      return;
    }
    setState(() {
      downloading = true;
      progress = 0;
      transferLabel = _t('Starting download…', '正在准备下载安装包…');
      error = null;
    });
    try {
      final mode = string(widget.db.preferences, 'downloadProxyMode', 'automatic');
      final custom = string(widget.db.preferences, 'downloadCustomProxyUrl');
      final file = await WindowsUpdateService.downloadAndVerifyInstaller(
        release,
        proxyMode: mode,
        customProxyUrl: custom,
        onProgress: (p, lbl) {
          if (mounted) {
            setState(() {
              progress = p;
              transferLabel = lbl;
            });
          }
        },
      );
      if (!mounted) return;
      await WindowsUpdateService.launchInstaller(file);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = widget.initialResult;
    final rel = res.release;
    final colors = Theme.of(context).colorScheme;
    final isAndroid = Platform.isAndroid;
    final upToDateText = isAndroid
        ? _t(
            'Planora $kWindowsAppVersion ($kWindowsBuildNumber) for Android is up to date.',
            '当前已是 Android 版最新正式版本：Planora $kWindowsAppVersion ($kWindowsBuildNumber)。',
          )
        : _t(
            'Planora $kWindowsAppVersion ($kWindowsBuildNumber) for Windows is up to date.',
            '当前已是 Windows 版最新正式版本：Planora $kWindowsAppVersion ($kWindowsBuildNumber)。',
          );
    final updateTitle = isAndroid
        ? _t('Software Update (Android)', 'Android 软件更新')
        : _t('Software Update (Windows)', 'Windows 软件更新');
    final newVersionText = rel == null
        ? ''
        : (isAndroid
            ? _t(
                'A new Android version is available: Planora ${rel.version}',
                '发现适用于 Android 的新版本：Planora ${rel.version}',
              )
            : _t(
                'A new Windows version is available: Planora ${rel.version}',
                '发现适用于 Windows 的新版本：Planora ${rel.version}',
              ));

    return AlertDialog(
      title: Row(
        children: [
          Mark(Glyph.refresh, size: 18, color: colors.primary),
          const SizedBox(width: 8),
          Text(updateTitle),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (res.error != null)
              Text(res.error!, style: TextStyle(color: colors.error))
            else if (!res.hasUpdate || rel == null)
              Text(upToDateText)
            else ...[
              Text(
                newVersionText,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
              ),
              const SizedBox(height: 6),
              Text(
                '${_t("Current Version", "当前版本")}: $kWindowsAppVersion ($kWindowsBuildNumber)',
                style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant),
              ),
              if (rel.releaseNotes.trim().isNotEmpty) ...[
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: SingleChildScrollView(
                    child: Text(
                      rel.releaseNotes.trim(),
                      style: const TextStyle(fontSize: 12.5, height: 1.45),
                    ),
                  ),
                ),
              ],
              if (downloading) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(value: progress > 0 ? progress : null),
                const SizedBox(height: 6),
                Text(
                  transferLabel,
                  style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(error!, style: TextStyle(color: colors.error, fontSize: 12)),
              ],
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: downloading ? null : () => Navigator.pop(context),
          child: Text(_t('Close', '关闭')),
        ),
        if (res.hasUpdate && rel != null)
          FilledButton(
            onPressed: downloading ? null : () => unawaited(_install(rel)),
            child: Text(_t('Download & Install', '下载并安装')),
          ),
      ],
    );
  }
}
