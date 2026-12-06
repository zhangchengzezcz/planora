import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

enum WritingExportLanguage {
  chinese('zh', '中文'),
  english('en', 'English');

  final String id;
  final String label;
  const WritingExportLanguage(this.id, this.label);
}

class WritingInterruptionSummary {
  final int count;
  final int totalBreakSeconds;

  const WritingInterruptionSummary({
    required this.count,
    required this.totalBreakSeconds,
  });
}

WritingInterruptionSummary computeWritingInterruptions(
  List<DateTime> chronologicalTimestamps,
  int intervalSeconds,
) {
  if (chronologicalTimestamps.length < 2) {
    return const WritingInterruptionSummary(count: 0, totalBreakSeconds: 0);
  }
  final threshold = math.max(intervalSeconds * 2 + 30, 180);
  var count = 0;
  var totalBreakSeconds = 0;
  for (var i = 1; i < chronologicalTimestamps.length; i++) {
    final gap = chronologicalTimestamps[i]
        .difference(chronologicalTimestamps[i - 1])
        .inSeconds;
    if (gap > threshold) {
      count++;
      totalBreakSeconds += math.max(0, gap - intervalSeconds);
    }
  }
  return WritingInterruptionSummary(
    count: count,
    totalBreakSeconds: totalBreakSeconds,
  );
}

enum WritingStoryboardFormat {
  pdf('pdf', 'PDF (A4)'),
  png('png', 'PNG');

  final String id;
  final String label;
  const WritingStoryboardFormat(this.id, this.label);
}

enum WritingStoryboardLayout {
  grid2x2('2x2', 2, 2, '2 × 2'),
  grid2x3('2x3', 2, 3, '2 × 3'),
  grid3x3('3x3', 3, 3, '3 × 3');

  final String id;
  final int columns;
  final int rows;
  final String label;
  int get framesPerPage => columns * rows;
  const WritingStoryboardLayout(this.id, this.columns, this.rows, this.label);
}

class WritingStoryboardOptions {
  final WritingStoryboardFormat format;
  final WritingStoryboardLayout layout;
  final WritingExportLanguage language;
  const WritingStoryboardOptions({
    this.format = WritingStoryboardFormat.pdf,
    this.layout = WritingStoryboardLayout.grid2x3,
    this.language = WritingExportLanguage.chinese,
  });
}

class WritingStoryboardExportResult {
  final String primaryPath;
  final List<String> outputPaths;
  final int pageCount;
  final int frameCount;
  final int byteSize;
  final WritingStoryboardFormat format;

  const WritingStoryboardExportResult({
    required this.primaryPath,
    required this.outputPaths,
    required this.pageCount,
    required this.frameCount,
    required this.byteSize,
    required this.format,
  });
}

class StoryboardFrameEntry {
  final String filePath;
  final DateTime capturedAt;
  final String note;

  const StoryboardFrameEntry({
    required this.filePath,
    required this.capturedAt,
    this.note = '',
  });
}

class PdfPageImage {
  final int width;
  final int height;
  final Uint8List? jpegBytes;
  final Uint8List? rgbBytes;

  const PdfPageImage({
    required this.width,
    required this.height,
    this.jpegBytes,
    this.rgbBytes,
  });
}

/// Builds a valid multi-page Portrait A4 (595 x 842 pt) PDF 1.4 document from raster pages.
Uint8List buildMultiPagePdf(List<PdfPageImage> pages) {
  if (pages.isEmpty) {
    throw ArgumentError('At least one page image is required.');
  }

  final out = BytesBuilder(copy: false);
  final offsets = <int>[0];

  void writeAscii(String s) => out.add(latin1.encode(s));

  int addObject(List<int> bodyBytes) {
    final objNum = offsets.length;
    offsets.add(out.length);
    writeAscii('$objNum 0 obj\n');
    out.add(bodyBytes);
    writeAscii('\nendobj\n');
    return objNum;
  }

  int addStreamObject(String dictHeader, Uint8List streamBytes) {
    final header = latin1.encode('$dictHeader\nstream\n');
    final footer = latin1.encode('\nendstream');
    final combined = BytesBuilder(copy: false)
      ..add(header)
      ..add(streamBytes)
      ..add(footer);
    return addObject(combined.toBytes());
  }

  writeAscii('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');

  final pageCount = pages.length;
  final kidsRefs = <String>[];
  for (var i = 0; i < pageCount; i++) {
    kidsRefs.add('${5 + i * 3} 0 R');
  }

  addObject(latin1.encode('<< /Type /Catalog /Pages 2 0 R >>'));
  addObject(
    latin1.encode(
      '<< /Type /Pages /Kids [${kidsRefs.join(' ')}] /Count $pageCount >>',
    ),
  );

  for (var i = 0; i < pageCount; i++) {
    final page = pages[i];
    final imageObjNum = 3 + i * 3;
    final contentObjNum = 4 + i * 3;

    if (page.jpegBytes != null && page.jpegBytes!.isNotEmpty) {
      addStreamObject(
        '<< /Type /XObject /Subtype /Image /Width ${page.width} /Height ${page.height} '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${page.jpegBytes!.length} >>',
        page.jpegBytes!,
      );
    } else if (page.rgbBytes != null && page.rgbBytes!.isNotEmpty) {
      final compressed = Uint8List.fromList(zlib.encode(page.rgbBytes!));
      addStreamObject(
        '<< /Type /XObject /Subtype /Image /Width ${page.width} /Height ${page.height} '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length ${compressed.length} >>',
        compressed,
      );
    } else {
      throw ArgumentError('Page $i has neither JPEG nor RGB bytes.');
    }

    final contentStream = latin1.encode('q\n595 0 0 842 0 0 cm\n/Im0 Do\nQ\n');
    addStreamObject(
      '<< /Length ${contentStream.length} >>',
      contentStream,
    );

    final pageDict =
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
        '/Resources << /XObject << /Im0 $imageObjNum 0 R >> >> '
        '/Contents $contentObjNum 0 R >>';
    addObject(latin1.encode(pageDict));
  }

  final xrefOffset = out.length;
  writeAscii('xref\n0 ${offsets.length}\n');
  writeAscii('0000000000 65535 f \n');
  for (var i = 1; i < offsets.length; i++) {
    final off = offsets[i].toString().padLeft(10, '0');
    writeAscii('$off 00000 n \n');
  }
  writeAscii(
    'trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\nstartxref\n$xrefOffset\n%%EOF\n',
  );
  return out.takeBytes();
}

String formatWritingInputStatsSummary({
  required int keyPresses,
  required int mouseClicks,
  required int mouseScrolls,
  required int mouseDistancePx,
  required int trackedSeconds,
  bool keyboardAuthorized = true,
  required bool chinese,
  bool includePrefix = true,
}) {
  final intFmt = NumberFormat('#,##0', 'en_US');
  String fmtInt(int v) => intFmt.format(math.max(0, v));
  String fmtDist(int px) {
    final clean = math.max(0, px);
    if (clean < 1000) return '$clean px';
    if (clean < 100000) return '${(clean / 1000.0).toStringAsFixed(1)}k px';
    return '${fmtInt(clean ~/ 1000)}k px';
  }

  final k = math.max(0, keyPresses);
  final kStr = fmtInt(k);
  String keyPart;
  if (!keyboardAuthorized && k == 0) {
    keyPart = chinese
        ? '键盘敲击 未授权采集'
        : 'Keystrokes (input permission not granted)';
  } else if (trackedSeconds >= 60 && k > 0) {
    final kpm = (k / (trackedSeconds / 60.0)).round();
    keyPart = chinese
        ? '键盘敲击 $kStr 次（约 ${fmtInt(kpm)} 次/分钟）'
        : 'Keystrokes $kStr (~${fmtInt(kpm)}/min)';
  } else {
    keyPart = chinese ? '键盘敲击 $kStr 次' : 'Keystrokes $kStr';
  }

  final clickPart = chinese
      ? '鼠标点击 ${fmtInt(mouseClicks)} 次'
      : 'Clicks ${fmtInt(mouseClicks)}';
  final scrollPart = chinese
      ? '滚轮滚动 ${fmtInt(mouseScrolls)} 次'
      : 'Scrolls ${fmtInt(mouseScrolls)}';
  final distPart = chinese
      ? '光标移动 ${fmtDist(mouseDistancePx)}'
      : 'Cursor travel ${fmtDist(mouseDistancePx)}';

  final body = [keyPart, clickPart, scrollPart, distPart]
      .join(includePrefix ? '    ' : ' · ');
  if (!includePrefix) return body;
  return (chinese ? '工作期间操作统计：' : 'Activity Stats (While Recording): ') + body;
}

Map<String, int> sanitizeWritingAppUsage(Map<Object?, Object?> raw) {
  final cleaned = <String, int>{};
  for (final entry in raw.entries) {
    final name = entry.key?.toString().trim() ?? '';
    final val = entry.value;
    final secs = val is num ? val.toInt() : 0;
    if (name.isNotEmpty && secs > 0) {
      cleaned[name] = (cleaned[name] ?? 0) + secs;
    }
  }
  return cleaned;
}

String formatWritingAppUsageSummary({
  required Map<String, int> appUsageSeconds,
  required bool chinese,
  bool includePrefix = true,
  int limit = 5,
}) {
  final cleaned = sanitizeWritingAppUsage(appUsageSeconds);
  final total = cleaned.values.fold<int>(0, (sum, v) => sum + v);
  if (total <= 0) return '';
  final entries = cleaned.entries.toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.toLowerCase().compareTo(b.key.toLowerCase());
    });

  String fmtSecs(int secs) {
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;
    if (h > 0) return chinese ? '$h小时$m分' : '${h}h ${m}m';
    if (m > 0) return chinese ? '$m分钟' : '${m}m';
    return chinese ? '$s秒' : '${s}s';
  }

  final parts = entries.take(math.max(1, limit)).map((e) {
    final pct = ((e.value / total) * 100.0).round();
    return '${e.key} ${fmtSecs(e.value)} ($pct%)';
  }).toList();
  final body = parts.join(' · ');
  if (!includePrefix) return body;
  return (chinese ? '应用使用时长：' : 'App Usage & Time: ') + body;
}

Future<WritingStoryboardExportResult> exportWritingStoryboard({
  required String projectTitle,
  String? linkedTaskTitle,
  required int intervalSeconds,
  required int totalActiveSeconds,
  required int totalProjectFrames,
  required List<DateTime> allProjectTimestamps,
  required List<StoryboardFrameEntry> selectedFrames,
  List<DateTime> excludedTimestamps = const [],
  List<DateTime> deletedTimestamps = const [],
  int inputKeyPresses = 0,
  int inputMouseClicks = 0,
  int inputMouseScrolls = 0,
  int inputMouseDistancePx = 0,
  int inputTrackedSeconds = 0,
  bool keyboardTelemetryAuthorized = false,
  Map<String, int> appUsageSeconds = const {},
  required WritingStoryboardOptions options,
  required String outputPath,
  MethodChannel channel = const MethodChannel('planora/window'),
  void Function(double progress)? onProgress,
}) async {
  final isChinese = options.language == WritingExportLanguage.chinese;
  if (selectedFrames.isEmpty) {
    throw StateError(
      isChinese ? '请至少选择一张截图后再生成 Storyboard。' : 'Select at least one frame.',
    );
  }

  final perPage = options.layout.framesPerPage;
  final pageCount = (selectedFrames.length / perPage).ceil();
  const pageW = 1414;
  const pageH = 2000;
  final dateFmt = DateFormat('yyyy-MM-dd HH:mm:ss');
  final effectiveTimestamps = <DateTime>[
    ...allProjectTimestamps,
    for (final t in deletedTimestamps)
      if (!allProjectTimestamps.contains(t)) t,
  ]..sort();
  final effectiveTotal = math.max(
    totalProjectFrames,
    selectedFrames.length + excludedTimestamps.length + deletedTimestamps.length,
  );
  final interruptions = computeWritingInterruptions(
    effectiveTimestamps,
    intervalSeconds,
  );

  final renderedImages = <ui.Image>[];
  try {
    for (var pageIndex = 0; pageIndex < pageCount; pageIndex++) {
      final start = pageIndex * perPage;
      final end = math.min(selectedFrames.length, start + perPage);
      final slice = selectedFrames.sublist(start, end);
      final img = await _renderStoryboardPageImage(
        width: pageW,
        height: pageH,
        projectTitle: projectTitle,
        linkedTaskTitle: linkedTaskTitle,
        intervalSeconds: intervalSeconds,
        totalActiveSeconds: totalActiveSeconds,
        totalProjectFrames: effectiveTotal,
        excludedTimestamps: excludedTimestamps,
        deletedTimestamps: deletedTimestamps,
        inputKeyPresses: inputKeyPresses,
        inputMouseClicks: inputMouseClicks,
        inputMouseScrolls: inputMouseScrolls,
        inputMouseDistancePx: inputMouseDistancePx,
        inputTrackedSeconds: inputTrackedSeconds,
        keyboardTelemetryAuthorized: keyboardTelemetryAuthorized,
        appUsageSeconds: appUsageSeconds,
        interruptions: interruptions,
        allSelectedFrames: selectedFrames,
        pageFrames: slice,
        startNumber: start + 1,
        pageIndex: pageIndex,
        pageCount: pageCount,
        layout: options.layout,
        chinese: isChinese,
        dateFmt: dateFmt,
      );
      renderedImages.add(img);
      onProgress?.call(((pageIndex + 1) / pageCount) * 0.75);
    }

    final outFile = File(outputPath);
    await outFile.parent.create(recursive: true);

    if (options.format == WritingStoryboardFormat.pdf) {
      final pdfPages = <PdfPageImage>[];
      for (var i = 0; i < renderedImages.length; i++) {
        final rawData = await renderedImages[i].toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        if (rawData == null) {
          throw StateError('Failed to extract pixels for storyboard page $i.');
        }
        final rgba = rawData.buffer.asUint8List(
          rawData.offsetInBytes,
          rawData.lengthInBytes,
        );

        Uint8List? jpeg;
        try {
          jpeg = await channel.invokeMethod<Uint8List>('encodeRgbaToJpeg', {
            'bytes': rgba,
            'width': pageW,
            'height': pageH,
            'quality': 90,
          });
        } on MissingPluginException {
          jpeg = null;
        } on PlatformException {
          jpeg = null;
        }

        if (jpeg != null && jpeg.isNotEmpty) {
          pdfPages.add(
            PdfPageImage(width: pageW, height: pageH, jpegBytes: jpeg),
          );
        } else {
          final rgb = Uint8List(pageW * pageH * 3);
          for (var src = 0, dst = 0; src + 3 < rgba.length; src += 4, dst += 3) {
            rgb[dst] = rgba[src];
            rgb[dst + 1] = rgba[src + 1];
            rgb[dst + 2] = rgba[src + 2];
          }
          pdfPages.add(PdfPageImage(width: pageW, height: pageH, rgbBytes: rgb));
        }
        onProgress?.call(0.75 + 0.25 * ((i + 1) / renderedImages.length));
      }

      final pdfBytes = buildMultiPagePdf(pdfPages);
      await outFile.writeAsBytes(pdfBytes, flush: true);
      return WritingStoryboardExportResult(
        primaryPath: outFile.path,
        outputPaths: [outFile.path],
        pageCount: pageCount,
        frameCount: selectedFrames.length,
        byteSize: pdfBytes.length,
        format: WritingStoryboardFormat.pdf,
      );
    } else {
      if (renderedImages.length <= 4) {
        final combinedH = pageH * renderedImages.length;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(
          recorder,
          Rect.fromLTWH(0, 0, pageW.toDouble(), combinedH.toDouble()),
        );
        for (var i = 0; i < renderedImages.length; i++) {
          canvas.drawImage(
            renderedImages[i],
            Offset(0, (i * pageH).toDouble()),
            Paint(),
          );
        }
        final pic = recorder.endRecording();
        final stitched = await pic.toImage(pageW, combinedH);
        final pngData = await stitched.toByteData(
          format: ui.ImageByteFormat.png,
        );
        stitched.dispose();
        pic.dispose();
        if (pngData == null) {
          throw StateError('Failed to encode storyboard PNG.');
        }
        final bytes = pngData.buffer.asUint8List(
          pngData.offsetInBytes,
          pngData.lengthInBytes,
        );
        await outFile.writeAsBytes(bytes, flush: true);
        onProgress?.call(1.0);
        return WritingStoryboardExportResult(
          primaryPath: outFile.path,
          outputPaths: [outFile.path],
          pageCount: pageCount,
          frameCount: selectedFrames.length,
          byteSize: bytes.length,
          format: WritingStoryboardFormat.png,
        );
      } else {
        final paths = <String>[];
        var totalSize = 0;
        final dot = outputPath.lastIndexOf('.');
        final stem = dot > 0 ? outputPath.substring(0, dot) : outputPath;
        for (var i = 0; i < renderedImages.length; i++) {
          final targetPath = i == 0 ? outputPath : '$stem-page${i + 1}.png';
          final pngData = await renderedImages[i].toByteData(
            format: ui.ImageByteFormat.png,
          );
          if (pngData == null) {
            throw StateError('Failed to encode storyboard PNG page ${i + 1}.');
          }
          final bytes = pngData.buffer.asUint8List(
            pngData.offsetInBytes,
            pngData.lengthInBytes,
          );
          await File(targetPath).writeAsBytes(bytes, flush: true);
          paths.add(targetPath);
          totalSize += bytes.length;
          onProgress?.call(0.75 + 0.25 * ((i + 1) / renderedImages.length));
        }
        return WritingStoryboardExportResult(
          primaryPath: paths.first,
          outputPaths: paths,
          pageCount: pageCount,
          frameCount: selectedFrames.length,
          byteSize: totalSize,
          format: WritingStoryboardFormat.png,
        );
      }
    }
  } finally {
    for (final img in renderedImages) {
      img.dispose();
    }
  }
}

Future<ui.Image> _renderStoryboardPageImage({
  required int width,
  required int height,
  required String projectTitle,
  String? linkedTaskTitle,
  required int intervalSeconds,
  required int totalActiveSeconds,
  required int totalProjectFrames,
  required List<DateTime> excludedTimestamps,
  required List<DateTime> deletedTimestamps,
  required int inputKeyPresses,
  required int inputMouseClicks,
  required int inputMouseScrolls,
  required int inputMouseDistancePx,
  required int inputTrackedSeconds,
  required bool keyboardTelemetryAuthorized,
  required Map<String, int> appUsageSeconds,
  required WritingInterruptionSummary interruptions,
  required List<StoryboardFrameEntry> allSelectedFrames,
  required List<StoryboardFrameEntry> pageFrames,
  required int startNumber,
  required int pageIndex,
  required int pageCount,
  required WritingStoryboardLayout layout,
  required bool chinese,
  required DateFormat dateFmt,
}) async {
  final decodedImages = <ui.Image?>[];
  for (final entry in pageFrames) {
    ui.Image? decoded;
    try {
      final file = File(entry.filePath);
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1200);
        final frameInfo = await codec.getNextFrame();
        decoded = frameInfo.image;
        codec.dispose();
      }
    } catch (_) {
      decoded = null;
    }
    decodedImages.add(decoded);
  }

  try {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    );

    // Pure white clean page background, pure black typography, zero borders or lines.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = const Color(0xFFFFFFFF),
    );

    final fontFamily = chinese ? 'Microsoft YaHei UI' : 'Segoe UI';
    const black = Color(0xFF000000);
    const marginX = 42.0;
    const footerH = 44.0;
    double gridTop = 36.0;

    if (pageIndex == 0) {
      double cursorY = 34.0;
      final titleH = _paintText(
        canvas,
        projectTitle,
        Offset(marginX, cursorY),
        width - marginX * 2,
        TextStyle(
          fontFamily: fontFamily,
          color: black,
          fontSize: 34,
          fontWeight: FontWeight.w700,
        ),
        maxLines: 2,
      );
      cursorY += titleH + 8.0;

      if (linkedTaskTitle != null && linkedTaskTitle.trim().isNotEmpty) {
        final taskH = _paintText(
          canvas,
          chinese
              ? '关联任务：$linkedTaskTitle'
              : 'Linked task: $linkedTaskTitle',
          Offset(marginX, cursorY),
          width - marginX * 2,
          TextStyle(
            fontFamily: fontFamily,
            color: black,
            fontSize: 20,
            fontWeight: FontWeight.w400,
          ),
          maxLines: 2,
        );
        cursorY += taskH + 6.0;
      }

      final rangeFmt = DateFormat('yyyy-MM-dd HH:mm');
      final firstDate = rangeFmt.format(allSelectedFrames.first.capturedAt);
      final lastDate = DateFormat('yyyy-MM-dd').format(allSelectedFrames.first.capturedAt) ==
              DateFormat('yyyy-MM-dd').format(allSelectedFrames.last.capturedAt)
          ? DateFormat('HH:mm').format(allSelectedFrames.last.capturedAt)
          : rangeFmt.format(allSelectedFrames.last.capturedAt);
      final speedLabel = intervalSeconds < 60
          ? (chinese ? '每 $intervalSeconds 秒' : 'Every ${intervalSeconds}s')
          : (chinese
              ? '每 ${intervalSeconds ~/ 60} 分钟'
              : 'Every ${intervalSeconds ~/ 60} min');
      final metaParts = <String>[
        '$firstDate – $lastDate',
        chinese
            ? '总时长：${_formatDuration(totalActiveSeconds, chinese: true)}'
            : 'Total time: ${_formatDuration(totalActiveSeconds, chinese: false)}',
        chinese ? '采集频率：$speedLabel' : 'Record speed: $speedLabel',
        if (interruptions.count > 0)
          chinese
              ? '中途中断：${interruptions.count} 次（共 ${_formatDuration(interruptions.totalBreakSeconds, chinese: true)}）'
              : 'Breaks: ${interruptions.count} (${_formatDuration(interruptions.totalBreakSeconds, chinese: false)})',
      ];
      final metaH = _paintText(
        canvas,
        metaParts.join('     '),
        Offset(marginX, cursorY),
        width - marginX * 2,
        TextStyle(
          fontFamily: fontFamily,
          color: black,
          fontSize: 19,
          fontWeight: FontWeight.w400,
        ),
        maxLines: 2,
      );
      cursorY += metaH + 10.0;

      final appUsageSummary = formatWritingAppUsageSummary(
        appUsageSeconds: appUsageSeconds,
        chinese: chinese,
        includePrefix: true,
      );
      if (appUsageSummary.isNotEmpty) {
        final appH = _paintText(
          canvas,
          appUsageSummary,
          Offset(marginX, cursorY),
          width - marginX * 2,
          TextStyle(
            fontFamily: fontFamily,
            color: black,
            fontSize: 19,
            fontWeight: FontWeight.w600,
          ),
          maxLines: 3,
        );
        cursorY += appH + 8.0;
      }

      final hasInputStats = inputTrackedSeconds > 0 ||
          inputKeyPresses > 0 ||
          inputMouseClicks > 0 ||
          inputMouseScrolls > 0 ||
          inputMouseDistancePx > 0;
      if (hasInputStats) {
        final statsText = formatWritingInputStatsSummary(
          keyPresses: inputKeyPresses,
          mouseClicks: inputMouseClicks,
          mouseScrolls: inputMouseScrolls,
          mouseDistancePx: inputMouseDistancePx,
          trackedSeconds: inputTrackedSeconds,
          keyboardAuthorized:
              keyboardTelemetryAuthorized || inputKeyPresses > 0,
          chinese: chinese,
          includePrefix: true,
        );
        final statsH = _paintText(
          canvas,
          statsText,
          Offset(marginX, cursorY),
          width - marginX * 2,
          TextStyle(
            fontFamily: fontFamily,
            color: black,
            fontSize: 19,
            fontWeight: FontWeight.w500,
          ),
          maxLines: 3,
        );
        cursorY += statsH + 10.0;
      }

      final hasOmissions = allSelectedFrames.length < totalProjectFrames ||
          excludedTimestamps.isNotEmpty ||
          deletedTimestamps.isNotEmpty;
      if (hasOmissions) {
        cursorY += 4.0;
        final anchorDay = DateFormat('yyyy-MM-dd').format(allSelectedFrames.first.capturedAt);
        String fmtStamp(DateTime dt) =>
            DateFormat('yyyy-MM-dd').format(dt) == anchorDay
                ? DateFormat('HH:mm:ss').format(dt)
                : DateFormat('MM-dd HH:mm').format(dt);

        String formatStampList(List<DateTime> stamps) {
          final sorted = [...stamps]..sort();
          final shown = sorted.take(24).map(fmtStamp).join(chinese ? '、' : ', ');
          if (sorted.length > 24) {
            return shown +
                (chinese
                    ? ' 等共 ${sorted.length} 处'
                    : ' (+${sorted.length - 24} more)');
          }
          return shown;
        }

        final detailParts = <String>[
          if (excludedTimestamps.isNotEmpty)
            chinese ? '未选 ${excludedTimestamps.length} 张' : '${excludedTimestamps.length} unselected',
          if (deletedTimestamps.isNotEmpty)
            chinese ? '已删除 ${deletedTimestamps.length} 张' : '${deletedTimestamps.length} deleted',
        ];
        final countLabel = chinese
            ? '完整性说明：已选 ${allSelectedFrames.length} / $totalProjectFrames 张${detailParts.isNotEmpty ? "（${detailParts.join("，")}）" : ""}'
            : 'Selection Audit: Selected ${allSelectedFrames.length} / $totalProjectFrames${detailParts.isNotEmpty ? " (${detailParts.join(", ")})" : ""}';
        final auditHeadH = _paintText(
          canvas,
          countLabel,
          Offset(marginX, cursorY),
          width - marginX * 2,
          TextStyle(
            fontFamily: fontFamily,
            color: black,
            fontSize: 21,
            fontWeight: FontWeight.w700,
          ),
          maxLines: 2,
        );
        cursorY += auditHeadH + 5.0;

        if (excludedTimestamps.isNotEmpty) {
          final line = (chinese ? '未选时间点：' : 'Unselected times: ') +
              formatStampList(excludedTimestamps);
          final h = _paintText(
            canvas,
            line,
            Offset(marginX, cursorY),
            width - marginX * 2,
            TextStyle(
              fontFamily: fontFamily,
              color: black,
              fontSize: 19,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 4,
          );
          cursorY += h + 4.0;
        }
        if (deletedTimestamps.isNotEmpty) {
          final line = (chinese ? '已删除时间点：' : 'Deleted times: ') +
              formatStampList(deletedTimestamps);
          final h = _paintText(
            canvas,
            line,
            Offset(marginX, cursorY),
            width - marginX * 2,
            TextStyle(
              fontFamily: fontFamily,
              color: black,
              fontSize: 19,
              fontWeight: FontWeight.w500,
            ),
            maxLines: 4,
          );
          cursorY += h + 4.0;
        }
        cursorY += 10.0;
      } else {
        cursorY += 4.0;
      }
      gridTop = cursorY + 8.0;
    }

    const colGap = 24.0;
    const rowGap = 22.0;
    final cols = layout.columns;
    final rows = layout.rows;
    final usableW = width - marginX * 2 - colGap * (cols - 1);
    final usableH = height - gridTop - footerH - rowGap * (rows - 1);
    final cellW = usableW / cols;
    final cellH = usableH / rows;

    for (var i = 0; i < pageFrames.length; i++) {
      final frame = pageFrames[i];
      final img = decodedImages[i];
      final col = i % cols;
      final row = i ~/ cols;
      final left = marginX + col * (cellW + colGap);
      final top = gridTop + row * (cellH + rowGap);

      final hasNote = frame.note.trim().isNotEmpty;
      final captionH = hasNote ? 56.0 : 32.0;
      final maxImgH = math.max(40.0, cellH - captionH - 8.0);

      var drawX = left;
      var drawW = cellW;
      var drawH = maxImgH;
      if (img != null) {
        final scale = math.min(
          cellW / img.width,
          maxImgH / img.height,
        );
        drawW = img.width * scale;
        drawH = img.height * scale;
        drawX = left + (cellW - drawW) / 2.0;
        final dest = Rect.fromLTWH(drawX, top, drawW, drawH);
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          dest,
          Paint()..filterQuality = FilterQuality.high,
        );
      }

      final seq = '#${startNumber + i}';
      final stamp = dateFmt.format(frame.capturedAt);
      final note = frame.note.trim();
      final caption = hasNote ? '$seq · $stamp\n$note' : '$seq · $stamp';
      _paintText(
        canvas,
        caption,
        Offset(drawX, top + drawH + 6.0),
        drawW,
        TextStyle(
          fontFamily: fontFamily,
          color: black,
          fontSize: layout == WritingStoryboardLayout.grid3x3 ? 19 : 21,
          fontWeight: FontWeight.w400,
          height: 1.25,
        ),
        maxLines: 2,
      );
    }

    // Centered pure black page number at bottom center.
    final pageNumberText = pageCount > 1 ? '${pageIndex + 1} / $pageCount' : '1';
    _paintText(
      canvas,
      pageNumberText,
      Offset(marginX, height - 38.0),
      width - marginX * 2,
      TextStyle(
        fontFamily: fontFamily,
        color: black,
        fontSize: 22,
        fontWeight: FontWeight.w400,
      ),
      align: TextAlign.center,
    );

    final picture = recorder.endRecording();
    final pageImage = await picture.toImage(width, height);
    picture.dispose();
    return pageImage;
  } finally {
    for (final img in decodedImages) {
      img?.dispose();
    }
  }
}

double _paintText(
  Canvas canvas,
  String text,
  Offset offset,
  double maxWidth,
  TextStyle style, {
  TextAlign align = TextAlign.left,
  int maxLines = 1,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: ui.TextDirection.ltr,
    textAlign: align,
    maxLines: maxLines,
    ellipsis: '…',
  )..layout(minWidth: align == TextAlign.center ? maxWidth : 0, maxWidth: maxWidth);
  final h = painter.height;
  painter.paint(canvas, offset);
  painter.dispose();
  return h;
}

String _formatDuration(int seconds, {required bool chinese}) {
  final mins = seconds ~/ 60;
  final hrs = mins ~/ 60;
  final rem = mins % 60;
  if (hrs > 0) return chinese ? '$hrs 小时 $rem 分钟' : '${hrs}h ${rem}m';
  if (mins > 0) return chinese ? '$mins 分钟' : '${mins}m';
  return chinese ? '$seconds 秒' : '${seconds}s';
}
