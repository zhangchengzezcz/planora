import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

enum WritingStoryboardFormat {
  pdf('pdf', 'PDF (A4)'),
  png('png', 'PNG');

  final String id;
  final String label;
  const WritingStoryboardFormat(this.id, this.label);
}

enum WritingStoryboardLayout {
  grid2x2('2x2', 2, 2, '2 × 2'),
  grid2x3('2x3', 3, 2, '2 × 3'),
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
  const WritingStoryboardOptions({
    this.format = WritingStoryboardFormat.pdf,
    this.layout = WritingStoryboardLayout.grid2x3,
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

/// Builds a valid multi-page A4 Landscape (842 x 595 pt) PDF 1.4 document from raster pages.
Uint8List buildMultiPagePdf(List<PdfPageImage> pages) {
  if (pages.isEmpty) {
    throw ArgumentError('At least one page image is required.');
  }

  final out = BytesBuilder(copy: false);
  final offsets = <int>[0]; // object 0 unused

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

  final pageObjNums = <int>[];
  // Reserve obj 1 = Catalog, obj 2 = Pages by building page resources first starting at obj 3?
  // Simpler: create Catalog (1) and Pages (2) placeholders? No, forward references are valid in PDF,
  // or write objects 3..N first and put Pages + Catalog at known positions, or precompute object numbers!
  // Let's write Pages = 2 with known pageObjNums by creating pages starting at index 3.
  //Wait: offsets must strictly be indexed 1..M in order! So pre-computing obj numbers is easy:
  // obj 1: Catalog (/Pages 2 0 R)
  // obj 2: Pages (/Kids [...] /Count K)
  // For page i (0..K-1):
  //   imageObj = 3 + i*3
  //   contentObj = 4 + i*3
  //   pageObj = 5 + i*3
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

    final contentStream = latin1.encode('q\n842 0 0 595 0 0 cm\n/Im0 Do\nQ\n');
    addStreamObject(
      '<< /Length ${contentStream.length} >>',
      contentStream,
    );

    final pageDict =
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 842 595] '
        '/Resources << /XObject << /Im0 $imageObjNum 0 R >> >> '
        '/Contents $contentObjNum 0 R >>';
    final addedPageObj = addObject(latin1.encode(pageDict));
    pageObjNums.add(addedPageObj);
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

Future<WritingStoryboardExportResult> exportWritingStoryboard({
  required String projectTitle,
  String? linkedTaskTitle,
  required int intervalSeconds,
  required int totalActiveSeconds,
  required int totalProjectFrames,
  required List<StoryboardFrameEntry> selectedFrames,
  required WritingStoryboardOptions options,
  required String outputPath,
  required bool chinese,
  MethodChannel channel = const MethodChannel('planora/window'),
  void Function(double progress)? onProgress,
}) async {
  if (selectedFrames.isEmpty) {
    throw StateError(
      chinese ? '请至少选择一张截图后再生成 Storyboard。' : 'Select at least one frame.',
    );
  }

  final perPage = options.layout.framesPerPage;
  final pageCount = (selectedFrames.length / perPage).ceil();
  const pageW = 2000;
  const pageH = 1414;
  final dateFmt = DateFormat('yyyy-MM-dd HH:mm:ss');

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
        totalProjectFrames: totalProjectFrames,
        allFrames: selectedFrames,
        pageFrames: slice,
        startNumber: start + 1,
        pageIndex: pageIndex,
        pageCount: pageCount,
        layout: options.layout,
        chinese: chinese,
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
            'quality': 88,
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
  required List<StoryboardFrameEntry> allFrames,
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
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: 960);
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

    // Background
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = const Color(0xFFF6F7FA),
    );

    const margin = 56.0;
    final headerH = pageIndex == 0 ? 124.0 : 72.0;

    _paintText(
      canvas,
      projectTitle,
      Offset(margin, 38),
      width - margin * 2 - 220,
      TextStyle(
        color: const Color(0xFF141821),
        fontSize: pageIndex == 0 ? 38 : 30,
        fontWeight: FontWeight.w700,
      ),
    );

    final pageStr = chinese
        ? '第 ${pageIndex + 1} / $pageCount 页'
        : 'Page ${pageIndex + 1} of $pageCount';
    _paintText(
      canvas,
      pageStr,
      Offset(width - margin - 220, 44),
      220,
      const TextStyle(
        color: Color(0xFF555E6F),
        fontSize: 22,
        fontWeight: FontWeight.w600,
      ),
      align: TextAlign.right,
    );

    if (pageIndex == 0) {
      final firstDate = dateFmt.format(allFrames.first.capturedAt);
      final lastDate = dateFmt.format(allFrames.last.capturedAt);
      final parts = <String>[
        if (linkedTaskTitle != null && linkedTaskTitle.trim().isNotEmpty)
          chinese ? '关联任务：$linkedTaskTitle' : 'Task: $linkedTaskTitle',
        '$firstDate → $lastDate',
        chinese
            ? '累计时长：${_formatDuration(totalActiveSeconds, chinese: true)}'
            : 'Active: ${_formatDuration(totalActiveSeconds, chinese: false)}',
        chinese ? '每 $intervalSeconds 秒' : 'Every ${intervalSeconds}s',
        chinese
            ? '已选 ${allFrames.length} / 共 $totalProjectFrames 张'
            : '${allFrames.length} of $totalProjectFrames shots',
      ];
      _paintText(
        canvas,
        parts.join('   ·   '),
        const Offset(margin, 94),
        width - margin * 2,
        const TextStyle(
          color: Color(0xFF4A5262),
          fontSize: 21,
          fontWeight: FontWeight.w500,
        ),
      );
    }

    final dividerY = 38.0 + headerH - 12.0;
    canvas.drawLine(
      Offset(margin, dividerY),
      Offset(width - margin, dividerY),
      Paint()
        ..color = const Color(0xFFD5DAE2)
        ..strokeWidth = 2.0,
    );

    final gridTop = dividerY + 24.0;
    const bottomMargin = 42.0;
    const gap = 28.0;
    final cols = layout.columns;
    final rows = layout.rows;
    final cellW = (width - margin * 2 - gap * (cols - 1)) / cols;
    final cellH = (height - gridTop - bottomMargin - gap * (rows - 1)) / rows;

    for (var i = 0; i < pageFrames.length; i++) {
      final frame = pageFrames[i];
      final img = decodedImages[i];
      final col = i % cols;
      final row = i ~/ cols;
      final left = margin + col * (cellW + gap);
      final top = gridTop + row * (cellH + gap);
      final cardRect = Rect.fromLTWH(left, top, cellW, cellH);
      final rrect = RRect.fromRectAndRadius(cardRect, const Radius.circular(16));

      canvas.drawRRect(rrect, Paint()..color = Colors.white);
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = const Color(0xFFD1D6E0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );

      final captionH = layout == WritingStoryboardLayout.grid3x3 ? 64.0 : 76.0;
      const pad = 12.0;
      final imgBox = Rect.fromLTWH(
        left + pad,
        top + pad,
        cellW - pad * 2,
        math.max(40.0, cellH - captionH - pad * 2),
      );
      canvas.drawRect(imgBox, Paint()..color = const Color(0xFFEDF0F5));

      if (img != null) {
        final scale = math.min(
          imgBox.width / img.width,
          imgBox.height / img.height,
        );
        final drawW = img.width * scale;
        final drawH = img.height * scale;
        final dest = Rect.fromLTWH(
          imgBox.center.dx - drawW / 2,
          imgBox.center.dy - drawH / 2,
          drawW,
          drawH,
        );
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          dest,
          Paint()..filterQuality = FilterQuality.high,
        );
      }

      final seq = '#${(startNumber + i).toString().padLeft(2, '0')}';
      final stamp = dateFmt.format(frame.capturedAt);
      final note = frame.note.trim();
      final caption = note.isEmpty ? '$seq  ·  $stamp' : '$seq  ·  $stamp\n$note';
      _paintText(
        canvas,
        caption,
        Offset(left + 16, top + cellH - captionH + 8),
        cellW - 32,
        TextStyle(
          color: const Color(0xFF282E3B),
          fontSize: layout == WritingStoryboardLayout.grid3x3 ? 17.5 : 19.5,
          fontWeight: FontWeight.w500,
          height: 1.25,
        ),
        maxLines: 2,
      );
    }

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

void _paintText(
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
  )..layout(maxWidth: maxWidth);
  painter.paint(canvas, offset);
  painter.dispose();
}

String _formatDuration(int seconds, {required bool chinese}) {
  final mins = seconds ~/ 60;
  final hrs = mins ~/ 60;
  final rem = mins % 60;
  if (hrs > 0) return chinese ? '$hrs 小时 $rem 分钟' : '${hrs}h ${rem}m';
  if (mins > 0) return chinese ? '$mins 分钟' : '${mins}m';
  return chinese ? '$seconds 秒' : '${seconds}s';
}
