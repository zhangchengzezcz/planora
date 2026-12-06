import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'workspace.dart';

enum GpuVendor { nvidia, amd, intel, other }

enum AccelerationBackend { auto, cuda, vulkan, rocm, sycl, cpu }

extension AccelerationBackendInfo on AccelerationBackend {
  String get id => name;

  String label(bool chinese) => switch (this) {
    AccelerationBackend.auto => chinese ? '自动推荐' : 'Automatic',
    AccelerationBackend.cuda => 'NVIDIA CUDA',
    AccelerationBackend.vulkan => 'Vulkan GPU',
    AccelerationBackend.rocm => 'AMD ROCm (HIP)',
    AccelerationBackend.sycl => 'Intel oneAPI SYCL',
    AccelerationBackend.cpu => chinese ? 'CPU 多核 (AVX2)' : 'CPU (AVX2)',
  };

  String shortBadge() => switch (this) {
    AccelerationBackend.auto => 'Auto',
    AccelerationBackend.cuda => 'CUDA',
    AccelerationBackend.vulkan => 'Vulkan',
    AccelerationBackend.rocm => 'ROCm',
    AccelerationBackend.sycl => 'SYCL',
    AccelerationBackend.cpu => 'CPU',
  };
}

class WindowsGpuInfo {
  final String name;
  final String pnpDeviceId;
  final int vramBytes;
  final String driverVersion;
  final GpuVendor vendor;
  final bool isVirtual;

  const WindowsGpuInfo({
    required this.name,
    required this.pnpDeviceId,
    required this.vramBytes,
    required this.driverVersion,
    required this.vendor,
    required this.isVirtual,
  });

  double get vramGB => vramBytes / 1073741824.0;
}

class WindowsHardwareReport {
  final List<WindowsGpuInfo> gpus;
  final int systemRamBytes;
  final int cpuThreads;

  const WindowsHardwareReport({
    required this.gpus,
    required this.systemRamBytes,
    required this.cpuThreads,
  });

  WindowsGpuInfo? get primaryHardwareGpu =>
      gpus.where((g) => !g.isVirtual).firstOrNull;

  WindowsGpuInfo? get primaryDisplayGpu => primaryHardwareGpu ?? gpus.firstOrNull;
}

class WindowsGpuDetector {
  static GpuVendor classifyVendor(String name, String pnpId) {
    final pnp = pnpId.toUpperCase();
    if (pnp.contains('VEN_10DE')) return GpuVendor.nvidia;
    if (pnp.contains('VEN_1002') || pnp.contains('VEN_1022')) return GpuVendor.amd;
    if (pnp.contains('VEN_8086')) return GpuVendor.intel;
    final lower = name.toLowerCase();
    if (lower.contains('nvidia') ||
        lower.contains('geforce') ||
        lower.contains('rtx') ||
        lower.contains('gtx') ||
        lower.contains('quadro') ||
        lower.contains('tesla')) {
      return GpuVendor.nvidia;
    }
    if (lower.contains('amd') ||
        lower.contains('radeon') ||
        lower.contains('ryzen') && lower.contains('graphics')) {
      return GpuVendor.amd;
    }
    if (lower.contains('intel') ||
        lower.contains('arc') ||
        lower.contains('iris') ||
        lower.contains('uhd graphics')) {
      return GpuVendor.intel;
    }
    return GpuVendor.other;
  }

  static bool isVirtualAdapter(String name, String pnpId) {
    final lower = '$name $pnpId'.toLowerCase();
    return lower.contains('microsoft basic display') ||
        lower.contains('microsoft remote') ||
        lower.contains('parallels') ||
        lower.contains('vmware') ||
        lower.contains('virtualbox') ||
        lower.contains('vbox') ||
        lower.contains('qxl') ||
        lower.contains('hyper-v') ||
        lower.contains('mirror driver');
  }

  static List<WindowsGpuInfo> parseWmiJson(String rawJson) {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) return const [];
    final decoded = jsonDecode(trimmed);
    final items = decoded is List ? decoded : [decoded];
    final out = <WindowsGpuInfo>[];
    for (final item in items) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final name = (map['Name'] ?? '').toString().trim();
      final pnp = (map['PNPDeviceID'] ?? '').toString().trim();
      if (name.isEmpty && pnp.isEmpty) continue;
      final ram = switch (map['AdapterRAM']) {
        final num n => n.toInt(),
        final String s => int.tryParse(s) ?? 0,
        _ => 0,
      };
      final driver = (map['DriverVersion'] ?? '').toString().trim();
      out.add(
        WindowsGpuInfo(
          name: name.isEmpty ? 'Display Adapter' : name,
          pnpDeviceId: pnp,
          vramBytes: math.max(0, ram),
          driverVersion: driver,
          vendor: classifyVendor(name, pnp),
          isVirtual: isVirtualAdapter(name, pnp),
        ),
      );
    }
    out.sort((a, b) {
      if (a.isVirtual != b.isVirtual) return a.isVirtual ? 1 : -1;
      final scoreA = switch (a.vendor) {
        GpuVendor.nvidia => 4,
        GpuVendor.amd => 3,
        GpuVendor.intel => 2,
        GpuVendor.other => 1,
      };
      final scoreB = switch (b.vendor) {
        GpuVendor.nvidia => 4,
        GpuVendor.amd => 3,
        GpuVendor.intel => 2,
        GpuVendor.other => 1,
      };
      if (scoreA != scoreB) return scoreB.compareTo(scoreA);
      return b.vramBytes.compareTo(a.vramBytes);
    });
    return out;
  }

  static AccelerationBackend recommendedBackend(WindowsHardwareReport report) {
    final gpu = report.primaryHardwareGpu;
    if (gpu == null) return AccelerationBackend.cpu;
    return switch (gpu.vendor) {
      GpuVendor.nvidia => AccelerationBackend.cuda,
      GpuVendor.amd || GpuVendor.intel => AccelerationBackend.vulkan,
      GpuVendor.other => AccelerationBackend.cpu,
    };
  }

  static List<AccelerationBackend> availableBackends(
    WindowsHardwareReport report,
  ) {
    final gpu = report.primaryHardwareGpu;
    if (gpu == null) {
      return const [AccelerationBackend.cpu, AccelerationBackend.vulkan];
    }
    return switch (gpu.vendor) {
      GpuVendor.nvidia => const [
        AccelerationBackend.cuda,
        AccelerationBackend.vulkan,
        AccelerationBackend.cpu,
      ],
      GpuVendor.amd => const [
        AccelerationBackend.vulkan,
        AccelerationBackend.rocm,
        AccelerationBackend.cpu,
      ],
      GpuVendor.intel => const [
        AccelerationBackend.vulkan,
        AccelerationBackend.sycl,
        AccelerationBackend.cpu,
      ],
      GpuVendor.other => const [
        AccelerationBackend.cpu,
        AccelerationBackend.vulkan,
      ],
    };
  }

  static Future<WindowsHardwareReport> detect() async {
    final threads = Platform.numberOfProcessors;
    if (!Platform.isWindows) {
      return WindowsHardwareReport(
        gpus: const [],
        systemRamBytes: 8 * 1073741824,
        cpuThreads: threads,
      );
    }
    var gpus = const <WindowsGpuInfo>[];
    var ram = 8 * 1073741824;
    try {
      final result = await Process.run('powershell', const [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        r"$g = Get-CimInstance Win32_VideoController | Select-Object Name,PNPDeviceID,AdapterRAM,DriverVersion; $m = (Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory; [PSCustomObject]@{gpus=@($g);ram=$m} | ConvertTo-Json -Depth 4 -Compress",
      ]).timeout(const Duration(seconds: 5));
      if (result.exitCode == 0) {
        final text = result.stdout.toString().trim();
        if (text.isNotEmpty) {
          final parsed = jsonDecode(text) as Map<String, dynamic>;
          final gpuJson = jsonEncode(parsed['gpus'] ?? []);
          gpus = parseWmiJson(gpuJson);
          if (parsed['ram'] is num) {
            ram = (parsed['ram'] as num).toInt();
          }
        }
      }
    } catch (_) {
      // Fall back to CPU-safe report if WMI timed out under restricted execution.
    }
    return WindowsHardwareReport(
      gpus: gpus,
      systemRamBytes: ram,
      cpuThreads: threads,
    );
  }
}

class WindowsModelTier {
  final String id;
  final String filename;
  final String enTitle;
  final String zhTitle;
  final String enSummary;
  final String zhSummary;
  final int expectedBytes;
  final String expectedSha256;
  final String downloadUrl;

  const WindowsModelTier({
    required this.id,
    required this.filename,
    required this.enTitle,
    required this.zhTitle,
    required this.enSummary,
    required this.zhSummary,
    required this.expectedBytes,
    required this.expectedSha256,
    required this.downloadUrl,
  });

  String title(bool chinese) => chinese ? zhTitle : enTitle;
  String summary(bool chinese) => chinese ? zhSummary : enSummary;

  static const q6k = WindowsModelTier(
    id: 'q6_k',
    filename: 'Planora-Mini-Win-v10-Q6_K.gguf',
    enTitle: 'Planora Mini v10 · High Precision (Q6_K)',
    zhTitle: 'Planora Mini v10 · 高精度版 (Q6_K)',
    enSummary:
        'Matches Mac v10 precision. Best for >= 4 GB VRAM NVIDIA/AMD/Intel GPUs or 8+ GB RAM.',
    zhSummary: '与 Mac v10 精度对齐，推荐 4 GB 以上显存独立/核显或 8 GB+ 内存设备。',
    expectedBytes: 891832992,
    expectedSha256:
        '895d43eb3fa5d4578b2f5544958fc9f299ad03f146404fd36e32e829c22008b9',
    downloadUrl:
        'https://github.com/zhangchengzezcz/planora/releases/download/mini-win-v10-gguf/Planora-Mini-Win-v10-Q6_K.gguf',
  );

  static const q4km = WindowsModelTier(
    id: 'q4_k_m',
    filename: 'Planora-Mini-Win-v10-Q4_K_M.gguf',
    enTitle: 'Planora Mini v10 · Fast Compact (Q4_K_M)',
    zhTitle: 'Planora Mini v10 · 轻量高速版 (Q4_K_M)',
    enSummary:
        'Smaller footprint & faster token generation for integrated GPUs or laptops.',
    zhSummary: '体积更小、吞吐更快，适合核显轻薄本与快速响应。',
    expectedBytes: 688067232,
    expectedSha256:
        '4f7b8a367f8ababa66e57ad4cdc6d2fa2316b129f72c9b66e6829cad42430b76',
    downloadUrl:
        'https://github.com/zhangchengzezcz/planora/releases/download/mini-win-v10-gguf/Planora-Mini-Win-v10-Q4_K_M.gguf',
  );

  static const all = [q6k, q4km];

  static WindowsModelTier byId(String id) =>
      all.where((t) => t.id == id).firstOrNull ?? q6k;
}

class LocalAiTelemetry extends ChangeNotifier {
  static const int defaultContextTokens = 32768;
  int maxContextTokens = defaultContextTokens;

  bool isGenerating = false;
  double? tokensPerSecond;
  double? firstTokenSeconds;
  int inputTokens = 0;
  int outputTokens = 0;
  String activeBackendLabel = 'CPU';
  String activeModelLabel = 'Planora Mini v10';

  int get contextTokens => inputTokens + outputTokens;
  double get contextUsageFraction =>
      (contextTokens / math.max(1, maxContextTokens)).clamp(0.0, 1.0);

  void updateMaxContextTokens(int value) {
    final normalized = value.clamp(4096, 131072);
    if (maxContextTokens != normalized) {
      maxContextTokens = normalized;
      notifyListeners();
    }
  }

  void beginGeneration({
    required String backendLabel,
    required String modelLabel,
    required int promptTokensEstimate,
  }) {
    isGenerating = true;
    activeBackendLabel = backendLabel;
    activeModelLabel = modelLabel;
    inputTokens = math.max(0, promptTokensEstimate);
    outputTokens = 0;
    tokensPerSecond = null;
    firstTokenSeconds = null;
    notifyListeners();
  }

  void updateProgress({
    required int generatedTokens,
    required double elapsedSeconds,
    double? ttftSeconds,
  }) {
    outputTokens = generatedTokens;
    if (ttftSeconds != null && ttftSeconds.isFinite) {
      firstTokenSeconds ??= ttftSeconds;
    }
    if (elapsedSeconds > 0.05 && generatedTokens > 0) {
      tokensPerSecond = generatedTokens / elapsedSeconds;
    }
    notifyListeners();
  }

  void finishGeneration() {
    isGenerating = false;
    notifyListeners();
  }
}

class WindowsLocalAiManager extends ChangeNotifier {
  final Workspace db;
  final LocalAiTelemetry telemetry = LocalAiTelemetry();

  WindowsHardwareReport? hardware;
  bool detectingHardware = false;
  bool downloadingModel = false;
  bool downloadingRuntime = false;
  double downloadProgress = 0;
  String downloadStatus = '';
  String? lastError;

  Process? _serverProcess;
  int? _serverPort;
  String? _loadedModelPath;
  AccelerationBackend? _loadedBackend;
  Completer<void>? _activeStreamCancel;

  WindowsLocalAiManager(this.db);

  Directory get rootDir => Directory('${db.folder.path}/local_ai');
  Directory get modelsDir => Directory('${rootDir.path}/models');
  Directory get runtimeDir => Directory('${rootDir.path}/runtime');

  WindowsModelTier get selectedTier =>
      WindowsModelTier.byId(string(db.preferences, 'winAiTier', 'q6_k'));

  AccelerationBackend get selectedBackendPref {
    final raw = string(db.preferences, 'winAiBackend', 'auto');
    return AccelerationBackend.values.where((b) => b.id == raw).firstOrNull ??
        AccelerationBackend.auto;
  }

  AccelerationBackend get effectiveBackend {
    final pref = selectedBackendPref;
    if (pref != AccelerationBackend.auto) return pref;
    final hw = hardware;
    return hw == null
        ? AccelerationBackend.vulkan
        : WindowsGpuDetector.recommendedBackend(hw);
  }

  bool get isReady =>
      installedModelPath(selectedTier) != null &&
      installedRuntimeExecutable(effectiveBackend) != null;

  bool get isServerRunning => _serverProcess != null && _serverPort != null;

  Future<void> initialize() async {
    await refreshHardware();
  }

  Future<void> refreshHardware() async {
    if (detectingHardware) return;
    detectingHardware = true;
    notifyListeners();
    try {
      hardware = await WindowsGpuDetector.detect();
    } finally {
      detectingHardware = false;
      notifyListeners();
    }
  }

  Future<void> selectTier(WindowsModelTier tier) async {
    await db.savePrefs({'winAiTier': tier.id});
    if (_loadedModelPath != null &&
        _loadedModelPath != installedModelPath(tier)) {
      await stopServer();
    }
    notifyListeners();
  }

  Future<void> selectBackend(AccelerationBackend backend) async {
    await db.savePrefs({'winAiBackend': backend.id});
    if (_loadedBackend != null && _loadedBackend != effectiveBackend) {
      await stopServer();
    }
    notifyListeners();
  }

  String? installedModelPath(WindowsModelTier tier) {
    final customMap = db.preferences['winAiCustomModelPaths'];
    if (customMap is Map && customMap[tier.id] is String) {
      final path = customMap[tier.id] as String;
      if (path.isNotEmpty && File(path).existsSync()) return path;
    }
    final standard = File('${modelsDir.path}/${tier.filename}');
    if (standard.existsSync() && standard.lengthSync() > 1024 * 1024) {
      return standard.path;
    }
    return null;
  }

  String? installedRuntimeExecutable(AccelerationBackend backend) {
    final resolved = backend == AccelerationBackend.auto
        ? effectiveBackend
        : backend;
    final customMap = db.preferences['winAiCustomRuntimeDirs'];
    if (customMap is Map && customMap[resolved.id] is String) {
      final exe = File('${customMap[resolved.id]}/llama-server.exe');
      if (exe.existsSync()) return exe.path;
    }
    final folder = Directory('${runtimeDir.path}/${resolved.id}');
    if (folder.existsSync()) {
      final direct = File('${folder.path}/llama-server.exe');
      if (direct.existsSync()) return direct.path;
      for (final ent in folder.listSync(recursive: true)) {
        if (ent is File &&
            ent.uri.pathSegments.last.toLowerCase() == 'llama-server.exe') {
          return ent.path;
        }
      }
    }
    // Check CPU fallback runtime if requested backend isn't installed yet
    if (resolved != AccelerationBackend.cpu) {
      final cpuFallback = File('${runtimeDir.path}/cpu/llama-server.exe');
      if (cpuFallback.existsSync()) return cpuFallback.path;
    }
    return null;
  }

  static Future<bool> hasGgufMagicHeader(File file) async {
    if (!await file.exists()) return false;
    final len = await file.length();
    if (len < 64) return false;
    final raf = await file.open();
    try {
      final magic = await raf.read(4);
      return magic.length == 4 &&
          magic[0] == 0x47 && // G
          magic[1] == 0x47 && // G
          magic[2] == 0x55 && // U
          magic[3] == 0x46; // F
    } finally {
      await raf.close();
    }
  }

  Future<void> importModelFile(String sourcePath, WindowsModelTier tier) async {
    lastError = null;
    final src = File(sourcePath);
    if (!await hasGgufMagicHeader(src)) {
      throw const FormatException('Selected file is not a valid GGUF model.');
    }
    await modelsDir.create(recursive: true);
    final target = File('${modelsDir.path}/${tier.filename}');
    final temp = File('${target.path}.part');
    await src.copy(temp.path);
    if (await target.exists()) await target.delete();
    await temp.rename(target.path);
    final map = <String, dynamic>{
      if (db.preferences['winAiCustomModelPaths'] is Map)
        ...Map<String, dynamic>.from(
          db.preferences['winAiCustomModelPaths'] as Map,
        ),
    };
    map[tier.id] = target.path;
    await db.savePrefs({'winAiCustomModelPaths': map, 'winAiTier': tier.id});
    await stopServer();
    notifyListeners();
  }

  Future<void> importRuntimeFolder(
    String folderPath,
    AccelerationBackend backend,
  ) async {
    lastError = null;
    final exe = File('$folderPath${Platform.pathSeparator}llama-server.exe');
    if (!await exe.exists()) {
      throw const FormatException('Selected folder does not contain llama-server.exe.');
    }
    final map = <String, dynamic>{
      if (db.preferences['winAiCustomRuntimeDirs'] is Map)
        ...Map<String, dynamic>.from(
          db.preferences['winAiCustomRuntimeDirs'] as Map,
        ),
    };
    map[backend.id] = folderPath;
    await db.savePrefs({
      'winAiCustomRuntimeDirs': map,
      'winAiBackend': backend.id,
    });
    await stopServer();
    notifyListeners();
  }

  Future<void> removeModel(WindowsModelTier tier) async {
    await stopServer();
    final path = installedModelPath(tier);
    if (path != null) {
      final f = File(path);
      if (f.parent.path == modelsDir.path && await f.exists()) {
        await f.delete();
      }
    }
    final map = <String, dynamic>{
      if (db.preferences['winAiCustomModelPaths'] is Map)
        ...Map<String, dynamic>.from(
          db.preferences['winAiCustomModelPaths'] as Map,
        ),
    }..remove(tier.id);
    await db.savePrefs({'winAiCustomModelPaths': map});
    notifyListeners();
  }

  Future<void> downloadModel(WindowsModelTier tier, {bool chinese = true}) async {
    if (downloadingModel) return;
    downloadingModel = true;
    downloadProgress = 0;
    downloadStatus = chinese ? '准备下载 ${tier.filename}...' : 'Preparing download...';
    lastError = null;
    notifyListeners();

    final client = HttpClient();
    try {
      await modelsDir.create(recursive: true);
      final target = File('${modelsDir.path}/${tier.filename}');
      final temp = File('${target.path}.part');
      final req = await client.getUrl(Uri.parse(tier.downloadUrl));
      req.headers.set('User-Agent', 'Planora-Windows/2.5.5');
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw HttpException(
          'HTTP ${res.statusCode} while downloading ${tier.filename}. You can also click Import .gguf below.',
        );
      }
      final total = res.contentLength > 0 ? res.contentLength : tier.expectedBytes;
      final sink = temp.openWrite();
      var received = 0;
      await for (final chunk in res) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          downloadProgress = (received / total).clamp(0.0, 1.0);
          final mbDone = (received / 1048576).toStringAsFixed(0);
          final mbTotal = (total / 1048576).toStringAsFixed(0);
          downloadStatus = '$mbDone MB / $mbTotal MB';
          notifyListeners();
        }
      }
      await sink.close();
      if (!await hasGgufMagicHeader(temp)) {
        await temp.delete();
        throw const FormatException('Downloaded file is not a valid GGUF binary.');
      }
      if (tier.expectedSha256.isNotEmpty) {
        downloadStatus = chinese ? '正在校验 SHA-256...' : 'Verifying SHA-256...';
        notifyListeners();
        final digest = await sha256File(temp);
        if (digest.toLowerCase() != tier.expectedSha256.toLowerCase()) {
          await temp.delete();
          throw const FormatException('SHA-256 checksum mismatch.');
        }
      }
      if (await target.exists()) await target.delete();
      await temp.rename(target.path);
      final map = <String, dynamic>{
        if (db.preferences['winAiCustomModelPaths'] is Map)
          ...Map<String, dynamic>.from(
            db.preferences['winAiCustomModelPaths'] as Map,
          ),
      };
      map[tier.id] = target.path;
      await db.savePrefs({'winAiCustomModelPaths': map, 'winAiTier': tier.id});
      downloadProgress = 1.0;
      downloadStatus = chinese ? '模型就绪' : 'Model Ready';
    } catch (e) {
      lastError = e.toString();
    } finally {
      client.close(force: true);
      downloadingModel = false;
      notifyListeners();
    }
  }

  Future<void> downloadRuntime(
    AccelerationBackend backend, {
    bool chinese = true,
  }) async {
    if (downloadingRuntime) return;
    final resolved = backend == AccelerationBackend.auto
        ? effectiveBackend
        : backend;
    downloadingRuntime = true;
    downloadProgress = 0;
    downloadStatus = chinese
        ? '正在获取 llama.cpp ${resolved.shortBadge()} 加速引擎列表...'
        : 'Fetching llama.cpp ${resolved.shortBadge()} runtime...';
    lastError = null;
    notifyListeners();

    final client = HttpClient();
    try {
      final relReq = await client.getUrl(
        Uri.parse('https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=8'),
      );
      relReq.headers.set('Accept', 'application/vnd.github+json');
      relReq.headers.set('User-Agent', 'Planora-Windows/2.5.5');
      final relRes = await relReq.close();
      final body = await utf8.decodeStream(relRes);
      if (relRes.statusCode != 200) {
        throw HttpException('GitHub API returned ${relRes.statusCode}');
      }
      final releases = (jsonDecode(body) as List).cast<Map<String, dynamic>>();
      Map<String, dynamic>? chosenRelease;
      List<String> urls = const [];
      for (final rel in releases) {
        final assets = (rel['assets'] as List? ?? []).cast<Map<String, dynamic>>();
        final matched = _matchRuntimeAssetUrls(assets, resolved);
        if (matched.isNotEmpty) {
          chosenRelease = rel;
          urls = matched;
          break;
        }
      }
      if (chosenRelease == null || urls.isEmpty) {
        throw StateError('No Windows x64 runtime asset found for ${resolved.shortBadge()}.');
      }

      final destDir = Directory('${runtimeDir.path}/${resolved.id}');
      if (await destDir.exists()) {
        await destDir.delete(recursive: true);
      }
      await destDir.create(recursive: true);

      for (var i = 0; i < urls.length; i++) {
        final url = urls[i];
        final zipFile = File('${destDir.path}/pkg_$i.zip');
        downloadStatus = chinese
            ? '正在下载加速组件 (${i + 1}/${urls.length})...'
            : 'Downloading accelerator (${i + 1}/${urls.length})...';
        notifyListeners();
        final req = await client.getUrl(Uri.parse(url));
        req.headers.set('User-Agent', 'Planora-Windows/2.5.5');
        final res = await req.close();
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw HttpException('HTTP ${res.statusCode} downloading runtime');
        }
        final total = res.contentLength;
        final sink = zipFile.openWrite();
        var got = 0;
        await for (final chunk in res) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) {
            downloadProgress = ((i + (got / total)) / urls.length).clamp(0.0, 1.0);
            notifyListeners();
          }
        }
        await sink.close();

        downloadStatus = chinese ? '正在解压引擎...' : 'Extracting engine...';
        notifyListeners();
        final ex = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          "Expand-Archive -LiteralPath '${zipFile.path}' -DestinationPath '${destDir.path}' -Force",
        ]);
        if (ex.exitCode != 0) {
          throw ProcessException('powershell', const ['Expand-Archive'], ex.stderr.toString());
        }
        await zipFile.delete();
      }
      await db.savePrefs({'winAiBackend': resolved.id});
      downloadProgress = 1.0;
      downloadStatus = chinese ? '${resolved.shortBadge()} 加速引擎已就绪' : 'Runtime Ready';
    } catch (e) {
      lastError = e.toString();
    } finally {
      client.close(force: true);
      downloadingRuntime = false;
      notifyListeners();
    }
  }

  static List<String> _matchRuntimeAssetUrls(
    List<Map<String, dynamic>> assets,
    AccelerationBackend backend,
  ) {
    String? findName(bool Function(String lower) test) {
      for (final a in assets) {
        final name = (a['name'] ?? '').toString();
        if (test(name.toLowerCase())) {
          return (a['browser_download_url'] ?? '').toString();
        }
      }
      return null;
    }

    if (backend == AccelerationBackend.cuda) {
      final mainUrl =
          findName(
            (n) =>
                n.startsWith('llama-') &&
                n.contains('bin-win-cuda-12.4-x64.zip'),
          ) ??
          findName(
            (n) =>
                n.startsWith('llama-') &&
                n.contains('bin-win-cuda-') &&
                n.endsWith('-x64.zip'),
          );
      final cudartUrl =
          findName(
            (n) =>
                n.startsWith('cudart-llama') &&
                n.contains('win-cuda-12.4-x64.zip'),
          ) ??
          findName(
            (n) =>
                n.startsWith('cudart-llama') &&
                n.contains('win-cuda-') &&
                n.endsWith('-x64.zip'),
          );
      if (mainUrl == null) return const [];
      return [mainUrl, ?cudartUrl];
    }
    if (backend == AccelerationBackend.rocm) {
      final mainUrl = findName(
        (n) =>
            n.startsWith('llama-') &&
            (n.contains('bin-win-rocm-') || n.contains('bin-win-hip-')) &&
            n.endsWith('-x64.zip'),
      );
      if (mainUrl == null) return const [];
      final hiprtUrl = findName(
        (n) =>
            (n.startsWith('rocm-') || n.startsWith('hip')) &&
            n.contains('win') &&
            n.endsWith('-x64.zip'),
      );
      return [mainUrl, ?hiprtUrl];
    }
    final pattern = switch (backend) {
      AccelerationBackend.vulkan => 'bin-win-vulkan-x64.zip',
      AccelerationBackend.sycl => 'bin-win-sycl-x64.zip',
      _ => 'bin-win-cpu-x64.zip',
    };
    final single = findName(
      (n) => n.startsWith('llama-') && n.contains(pattern) && n.endsWith('-x64.zip'),
    );
    return single == null ? const [] : [single];
  }

  Future<int> _pickFreePort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  int recommendedContextTokens() {
    final hw = hardware;
    final ramBytes = hw?.systemRamBytes ?? (16 * 1073741824);
    final vramBytes = hw?.primaryHardwareGpu?.vramBytes ?? 0;
    if (ramBytes >= 24 * 1073741824 || vramBytes >= 8 * 1073741824) {
      return 65536;
    }
    if (ramBytes >= 12 * 1073741824 || vramBytes >= 4 * 1073741824) {
      return 32768;
    }
    return 16384;
  }

  Future<Uri> ensureServerRunning() async {
    final tier = selectedTier;
    final modelPath = installedModelPath(tier);
    if (modelPath == null) {
      throw StateError('Planora Mini GGUF model is not installed.');
    }
    final backend = effectiveBackend;
    final exePath = installedRuntimeExecutable(backend);
    if (exePath == null) {
      throw StateError('Local acceleration engine (llama-server.exe) is not installed.');
    }
    if (_serverProcess != null &&
        _serverPort != null &&
        _loadedModelPath == modelPath &&
        _loadedBackend == backend) {
      return Uri.parse('http://127.0.0.1:$_serverPort/v1/chat/completions');
    }
    await stopServer();
    final port = await _pickFreePort();
    final ctxTokens = recommendedContextTokens();
    telemetry.updateMaxContextTokens(ctxTokens);
    final threads = math.max(2, ((hardware?.cpuThreads ?? 8) * 3) ~/ 4);
    final useCpuOnly = backend == AccelerationBackend.cpu ||
        (hardware?.primaryHardwareGpu == null && backend == AccelerationBackend.auto);
    final ngl = useCpuOnly ? '0' : '99';

    final exeFile = File(exePath);
    _serverProcess = await Process.start(
      exePath,
      [
        '-m',
        modelPath,
        '--host',
        '127.0.0.1',
        '--port',
        '$port',
        '-c',
        '$ctxTokens',
        '-ctk',
        'q8_0',
        '-ctv',
        'q8_0',
        '-ngl',
        ngl,
        '-t',
        '$threads',
        '--jinja',
      ],
      workingDirectory: exeFile.parent.path,
    );
    _serverPort = port;
    _loadedModelPath = modelPath;
    _loadedBackend = backend;

    unawaited(_serverProcess!.stdout.drain<void>().catchError((_) {}));
    unawaited(_serverProcess!.stderr.drain<void>().catchError((_) {}));
    unawaited(_serverProcess!.exitCode.then((_) {
      _serverProcess = null;
      _serverPort = null;
    }));

    final client = HttpClient();
    try {
      final healthUri = Uri.parse('http://127.0.0.1:$port/health');
      for (var i = 0; i < 60; i++) {
        if (_serverProcess == null) {
          throw StateError('Local AI engine exited unexpectedly.');
        }
        try {
          final req = await client.getUrl(healthUri);
          final res = await req.close().timeout(const Duration(seconds: 2));
          await res.drain<void>();
          if (res.statusCode == 200) {
            return Uri.parse('http://127.0.0.1:$port/v1/chat/completions');
          }
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      throw TimeoutException('Timed out waiting for local AI server to load weights.');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> stopServer() async {
    _activeStreamCancel?.complete();
    _activeStreamCancel = null;
    final proc = _serverProcess;
    _serverProcess = null;
    _serverPort = null;
    _loadedModelPath = null;
    _loadedBackend = null;
    if (proc != null) {
      proc.kill(ProcessSignal.sigterm);
    }
  }

  void cancelActiveGeneration() {
    if (_activeStreamCancel != null && !_activeStreamCancel!.isCompleted) {
      _activeStreamCancel!.complete();
    }
  }

  Future<String> streamChat({
    required List<RecordData> messages,
    required void Function(String accumulatedContent, String accumulatedReasoning)
        onUpdate,
    int maxTokens = 2048,
    double temperature = 0.55,
    double topP = 0.88,
    double repeatPenalty = 1.08,
  }) async {
    final endpoint = await ensureServerRunning();
    final backend = _loadedBackend ?? effectiveBackend;
    final tier = selectedTier;
    final promptChars = messages.fold<int>(
      0,
      (sum, m) => sum + (m['content']?.toString().length ?? 0),
    );
    telemetry.beginGeneration(
      backendLabel: backend.shortBadge(),
      modelLabel: tier.filename.replaceAll('.gguf', ''),
      promptTokensEstimate: math.max(16, (promptChars / 3.2).round()),
    );

    final cancel = Completer<void>();
    _activeStreamCancel = cancel;
    final sw = Stopwatch()..start();
    final contentBuf = StringBuffer();
    final reasonBuf = StringBuffer();
    var tokenCount = 0;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(endpoint);
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode({
          'model': tier.filename,
          'messages': messages,
          'temperature': temperature,
          if (temperature > 0) 'top_p': topP,
          if (temperature > 0) 'repeat_penalty': repeatPenalty,
          'max_tokens': maxTokens,
          'stream': true,
          'chat_template_kwargs': {'enable_thinking': false},
        }),
      );
      final res = await req.close();
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final err = await utf8.decodeStream(res);
        throw HttpException('Local AI HTTP ${res.statusCode}: $err');
      }

      var pendingLine = '';
      await for (final text in res.transform(utf8.decoder)) {
        if (cancel.isCompleted) break;
        pendingLine += text;
        final lines = pendingLine.split('\n');
        pendingLine = lines.removeLast();
        for (final rawLine in lines) {
          final line = rawLine.trim();
          if (!line.startsWith('data:')) continue;
          final data = line.substring(5).trim();
          if (data == '[DONE]') break;
          try {
            final obj = jsonDecode(data) as Map<String, dynamic>;
            final choices = obj['choices'] as List?;
            if (choices == null || choices.isEmpty) continue;
            final delta =
                (choices.first as Map<String, dynamic>)['delta']
                    as Map<String, dynamic>?;
            if (delta == null) continue;
            final c = delta['content'];
            final r = delta['reasoning_content'];
            var updated = false;
            if (r is String && r.isNotEmpty) {
              reasonBuf.write(r);
              tokenCount++;
              updated = true;
            }
            if (c is String && c.isNotEmpty) {
              contentBuf.write(c);
              tokenCount++;
              updated = true;
            }
            if (updated) {
              telemetry.updateProgress(
                generatedTokens: tokenCount,
                elapsedSeconds: sw.elapsedMilliseconds / 1000.0,
                ttftSeconds: tokenCount == 1
                    ? sw.elapsedMilliseconds / 1000.0
                    : null,
              );
              onUpdate(contentBuf.toString(), reasonBuf.toString());
            }
          } catch (_) {}
        }
      }
      return contentBuf.toString();
    } finally {
      telemetry.finishGeneration();
      _activeStreamCancel = null;
      client.close(force: true);
    }
  }

  Future<void> disposeManager() async {
    await stopServer();
    telemetry.dispose();
  }
}

/// Pure-Dart SHA-256 digest for GGUF verification without extra packages,
/// executed on a background isolate so large models never stall UI frames.
Future<String> sha256File(File file) => Isolate.run(() => _sha256FileSync(file.path));

Future<String> _sha256FileSync(String path) async {
  final file = File(path);
  const k = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
  final h = Uint32List.fromList([
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ]);
  final w = Uint32List(64);
  int rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xffffffff;

  void processBlock(Uint8List block, int offset) {
    for (var i = 0; i < 16; i++) {
      final j = offset + i * 4;
      w[i] = ((block[j] << 24) |
              (block[j + 1] << 16) |
              (block[j + 2] << 8) |
              block[j + 3]) &
          0xffffffff;
    }
    for (var i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    var a = h[0], b = h[1], c = h[2], d = h[3];
    var e = h[4], f = h[5], g = h[6], hh = h[7];
    for (var i = 0; i < 64; i++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final temp1 = (hh + s1 + ch + k[i] + w[i]) & 0xffffffff;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }
    h[0] = (h[0] + a) & 0xffffffff;
    h[1] = (h[1] + b) & 0xffffffff;
    h[2] = (h[2] + c) & 0xffffffff;
    h[3] = (h[3] + d) & 0xffffffff;
    h[4] = (h[4] + e) & 0xffffffff;
    h[5] = (h[5] + f) & 0xffffffff;
    h[6] = (h[6] + g) & 0xffffffff;
    h[7] = (h[7] + hh) & 0xffffffff;
  }

  final buffer = BytesBuilder(copy: false);
  var totalBytes = 0;
  await for (final chunk in file.openRead()) {
    totalBytes += chunk.length;
    buffer.add(chunk);
    if (buffer.length >= 64) {
      final bytes = buffer.takeBytes();
      var off = 0;
      while (off + 64 <= bytes.length) {
        processBlock(bytes, off);
        off += 64;
      }
      if (off < bytes.length) {
        buffer.add(Uint8List.sublistView(bytes, off));
      }
    }
  }
  final rem = buffer.takeBytes();
  final bitLen = totalBytes * 8;
  final padLen = ((56 - (rem.length + 1)) % 64 + 64) % 64;
  final tail = Uint8List(rem.length + 1 + padLen + 8);
  tail.setAll(0, rem);
  tail[rem.length] = 0x80;
  for (var i = 0; i < 8; i++) {
    tail[tail.length - 1 - i] = (bitLen >> (i * 8)) & 0xff;
  }
  for (var off = 0; off < tail.length; off += 64) {
    processBlock(tail, off);
  }
  return [for (final v in h) v.toRadixString(16).padLeft(8, '0')].join();
}
