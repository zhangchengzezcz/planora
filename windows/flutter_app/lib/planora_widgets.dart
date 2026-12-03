import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'glyphs.dart';
import 'workspace.dart';

const Color kPlanoraGreen = Color(0xFF1AA385);
const Color kPlanoraDeepGreen = Color(0xFF0A8F74);
const Color kPlanoraDeepGreenDark = Color(0xFF56D4BA);

Color planoraDeepGreen(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? kPlanoraDeepGreenDark
    : kPlanoraDeepGreen;

/// Strips ManageBac prefixes/grade suffixes so names match macOS short subject labels.
String shortSubjectName(String raw) {
  var name = raw.trim();
  if (name.isEmpty) return '';
  name = name.replaceFirst(RegExp(r'^(?:HS|MS|DP|IB)\s+', caseSensitive: false), '');
  name = name.replaceFirst(RegExp(r'\s*\((?:Grade|Gr\.?)\s*\d+\)\s*$', caseSensitive: false), '');
  name = name.replaceFirst(RegExp(r'^PDP\s+', caseSensitive: false), '');
  name = name.replaceFirst(RegExp(r'\s+PDP\d*\b', caseSensitive: false), '');
  name = name.replaceFirst(RegExp(r'\s+\d+$'), '');
  name = name.trim();
  final lower = name.toLowerCase();
  if (lower == 'gp' || lower.startsWith('gp ')) return 'Global Perspectives';
  if (lower == 'math' || lower.startsWith('math ')) return 'Mathematics';
  if (lower == 'chem' || lower.startsWith('chem ')) return 'Chemistry';
  return name.isEmpty ? raw.trim() : name;
}

/// Unified subject palette matching macOS `GradeEntry.tint(for:)` 1:1.
Color subjectTint(String subject) {
  final name = subject.toLowerCase();
  if (name.contains('physics') || name.contains('物理')) {
    return const Color(0xFF0D948F);
  }
  if (name.contains('chem') || name.contains('化学')) {
    return const Color(0xFFDB5E33);
  }
  if (name.contains('math') || name.contains('数学')) {
    return const Color(0xFF3B66DE);
  }
  if (name.contains('chinese') || name.contains('语文')) {
    return const Color(0xFFB84A8A);
  }
  if (name.contains('english') || name.contains('英语')) {
    return const Color(0xFF5C8229);
  }
  const palette = <Color>[
    Color(0xFF06B6D4),
    Color(0xFF5856D6),
    Color(0xFF10B981),
    Color(0xFFEC4899),
    Color(0xFFF97316),
    Color(0xFF14B8A6),
  ];
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final byte in utf8.encode(subject)) {
    hash = ((hash ^ BigInt.from(byte)) * prime) & mask;
  }
  final idx = (hash % BigInt.from(palette.length)).toInt();
  return palette[idx];
}

/// Formats numeric score cleanly without trailing `.0`.
String formatScoreNumber(num value) {
  final d = value.toDouble();
  if ((d - d.roundToDouble()).abs() < 0.0001) {
    return d.round().toString();
  }
  return d.toStringAsFixed(1);
}

bool isManageBacTask(RecordData task) =>
    string(task, 'externalSourceRawValue') == 'manageBac' ||
    string(task, 'source') == 'managebac' ||
    string(task, 'externalURLString').contains('managebac.');

bool isManageBacCompleted(RecordData task) =>
    string(task, 'remoteStatus').toLowerCase() == 'completed' ||
    (isManageBacTask(task) && task['isCompleted'] == true);

String? manageBacAssessmentSummary(RecordData task) {
  final grade = string(task, 'remoteGradeText').trim();
  final earned = (task['remoteScoreEarned'] as num?)?.toDouble();
  final possible = (task['remoteScorePossible'] as num?)?.toDouble();
  String? scorePart;
  if (earned != null && earned.isFinite) {
    scorePart = (possible != null && possible.isFinite && possible > 0)
        ? '${formatScoreNumber(earned)} / ${formatScoreNumber(possible)}'
        : formatScoreNumber(earned);
  }
  if (grade.isNotEmpty && scorePart != null) return '$grade · $scorePart';
  if (grade.isNotEmpty) return grade;
  return scorePart;
}

Widget manageBacCompletedBadge(
  BuildContext context, {
  bool compact = false,
}) {
  final color = planoraDeepGreen(context);
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  return Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Mark(Glyph.checkSeal, size: compact ? 13 : 14, color: color),
      const SizedBox(width: 5),
      Text(
        zh ? 'ManageBac · 已完成' : 'ManageBac · Completed',
        style: TextStyle(
          fontSize: compact ? 11.5 : 12.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    ],
  );
}

Widget manageBacTaskBadges(
  BuildContext context,
  RecordData task, {
  bool showScore = true,
  bool compact = false,
}) {
  if (!isManageBacTask(task)) return const SizedBox.shrink();
  final summary = showScore ? manageBacAssessmentSummary(task) : null;
  final completed = isManageBacCompleted(task);
  if (summary == null && !completed) return const SizedBox.shrink();
  final color = planoraDeepGreen(context);
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (summary != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Mark(Glyph.chartBar, size: compact ? 12 : 13, color: color),
              const SizedBox(width: 5),
              Text(
                summary,
                style: TextStyle(
                  fontSize: compact ? 11.5 : 12.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      if (completed) manageBacCompletedBadge(context, compact: compact),
    ],
  );
}

/// Clean rounded popup selector matching macOS controls with zero MaterialIcons.
class PlanoraDropdown<T> extends StatelessWidget {
  final T value;
  final List<(T value, String label)> items;
  final ValueChanged<T> onChanged;
  final String? labelText;
  final double radius;
  final EdgeInsets padding;
  final double fontSize;
  final bool expanded;

  const PlanoraDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.labelText,
    this.radius = 10,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    this.fontSize = 13,
    this.expanded = false,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final activeItem = items.where((e) => e.$1 == value).firstOrNull ?? items.firstOrNull;
    final currentLabel = activeItem?.$2 ?? '';
    final fill = dark ? const Color(0xff23252b) : Colors.white;
    final border = dark
        ? Colors.white.withValues(alpha: .12)
        : Colors.black.withValues(alpha: .10);

    return PopupMenuButton<T>(
      initialValue: activeItem?.$1,
      tooltip: labelText ?? currentLabel,
      color: dark ? const Color(0xff282a30) : Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: border),
      ),
      onSelected: onChanged,
      itemBuilder: (ctx) => [
        for (final entry in items)
          PopupMenuItem<T>(
            value: entry.$1,
            height: 36,
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: entry.$1 == value
                      ? Mark(Glyph.check, size: 13, color: colors.primary)
                      : null,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    entry.$2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: entry.$1 == value ? FontWeight.w600 : FontWeight.w400,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: border, width: 0.9),
        ),
        child: Padding(
          padding: padding,
          child: Row(
            mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
            children: [
              if (labelText != null && labelText!.isNotEmpty) ...[
                Text(
                  '$labelText: ',
                  style: TextStyle(
                    fontSize: fontSize - 1,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
              if (expanded)
                Expanded(
                  child: Text(
                    currentLabel,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w500,
                      color: colors.onSurface,
                    ),
                  ),
                )
              else
                Flexible(
                  child: Text(
                    currentLabel,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w500,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              const SizedBox(width: 8),
              Mark(Glyph.down, size: 12, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

enum GradeDisplayMode { numbers, bars, line }

class GradeEntry {
  final String id;
  final String title;
  final String subject;
  final DateTime date;
  final String result;
  final String gradeText;
  final double? earned;
  final double? possible;
  final double? fraction;
  final Color tint;
  final RecordData? taskRecord;
  final RecordData? assessmentRecord;

  GradeEntry({
    required this.id,
    required this.title,
    required this.subject,
    required this.date,
    required this.result,
    this.gradeText = '',
    this.earned,
    this.possible,
    this.fraction,
    required this.tint,
    this.taskRecord,
    this.assessmentRecord,
  });

  static GradeEntry? fromTask(RecordData task) {
    if (task['deletedDate'] != null ||
        task['archivedDate'] != null ||
        !isManageBacTask(task)) {
      return null;
    }
    final summary = manageBacAssessmentSummary(task);
    if (summary == null) return null;
    final earned = (task['remoteScoreEarned'] as num?)?.toDouble();
    final possible = (task['remoteScorePossible'] as num?)?.toDouble();
    final double? fraction =
        (earned != null &&
            possible != null &&
            earned.isFinite &&
            possible.isFinite &&
            possible > 0)
        ? (earned / possible).clamp(0.0, 1.0)
        : null;
    final subject = string(task, 'subject');
    final date =
        taskDate(task, 'deadline') ??
        DateTime.tryParse(string(task, 'createdDate'))?.toLocal() ??
        DateTime.now();
    return GradeEntry(
      id: string(task, 'id', string(task, 'title')),
      title: string(task, 'title'),
      subject: subject,
      date: date,
      result: summary,
      gradeText: string(task, 'remoteGradeText').trim(),
      earned: earned,
      possible: possible,
      fraction: fraction,
      tint: subjectTint(subject),
      taskRecord: task,
    );
  }

  static GradeEntry? fromAssessment(RecordData row) {
    final earned = (row['earnedScore'] as num?)?.toDouble();
    final possible = (row['maximumScore'] as num?)?.toDouble();
    if (earned == null && possible == null) return null;
    final subject = string(row, 'subject');
    final frac =
        (earned != null && possible != null && possible > 0)
        ? (earned / possible).clamp(0.0, 1.0)
        : null;
    final date =
        DateTime.tryParse(string(row, 'date'))?.toLocal() ?? DateTime.now();
    return GradeEntry(
      id: string(row, 'id', string(row, 'title')),
      title: string(row, 'title'),
      subject: subject,
      date: date,
      result:
          '${earned != null ? formatScoreNumber(earned) : '—'} / ${possible != null ? formatScoreNumber(possible) : '—'}',
      earned: earned,
      possible: possible,
      fraction: frac,
      tint: subjectTint(subject),
      assessmentRecord: row,
    );
  }
}

class GradeChartView extends StatelessWidget {
  final List<GradeEntry> entries;
  final GradeDisplayMode mode;

  const GradeChartView({
    super.key,
    required this.entries,
    required this.mode,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final chinese = Localizations.localeOf(context).languageCode == 'zh';
    final plotted = entries.where((e) => e.fraction != null).toList();
    if (plotted.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          chinese ? '暂无可绘制的数值成绩' : 'No comparable numeric scores yet',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
      );
    }

    if (mode == GradeDisplayMode.bars) {
      return SizedBox(
        height: 224,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: plotted.length,
          separatorBuilder: (_, _) => const SizedBox(width: 12),
          itemBuilder: (context, index) {
            final entry = plotted[index];
            final ratio = (entry.fraction ?? 0).clamp(0.0, 1.0);
            return Container(
              width: 136,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: entry.tint.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.result,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: LayoutBuilder(
                        builder: (_, c) => Container(
                          width: double.infinity,
                          height: math.max(4, c.maxHeight * ratio),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                entry.tint,
                                entry.tint.withValues(alpha: .72),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    shortSubjectName(entry.subject),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    DateFormat.MMMd(chinese ? 'zh_CN' : 'en_US').format(entry.date),
                    style: TextStyle(
                      fontSize: 10.5,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      );
    }

    final sorted = [...plotted]..sort((a, b) => a.date.compareTo(b.date));
    final subjects = <String>{for (final e in sorted) e.subject}.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 220,
          width: double.infinity,
          child: CustomPaint(
            painter: _GradeLineChartPainter(
              entries: sorted,
              textColor: colors.onSurface,
              mutedColor: colors.onSurfaceVariant,
              gridColor: colors.outlineVariant.withValues(alpha: .45),
            ),
          ),
        ),
        if (subjects.length > 1) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final s in subjects)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: subjectTint(s),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      shortSubjectName(s),
                      style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _GradeLineChartPainter extends CustomPainter {
  final List<GradeEntry> entries;
  final Color textColor;
  final Color mutedColor;
  final Color gridColor;

  const _GradeLineChartPainter({
    required this.entries,
    required this.textColor,
    required this.mutedColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 36.0;
    const rightPad = 20.0;
    const topPad = 24.0;
    const bottomPad = 26.0;
    final plotW = math.max(20.0, size.width - leftPad - rightPad);
    final plotH = math.max(20.0, size.height - topPad - bottomPad);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;

    for (final pct in [0, 50, 100]) {
      final y = topPad + plotH * (1 - pct / 100.0);
      canvas.drawLine(Offset(leftPad, y), Offset(leftPad + plotW, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: '$pct%',
          style: TextStyle(fontSize: 10.5, color: mutedColor),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }

    final bySubject = <String, List<(int, GradeEntry)>>{};
    for (var i = 0; i < entries.length; i++) {
      (bySubject[entries[i].subject] ??= []).add((i, entries[i]));
    }

    Offset pointFor(int idx, double frac) {
      final x = entries.length <= 1
          ? leftPad + plotW / 2
          : leftPad + plotW * (idx / (entries.length - 1));
      final y = topPad + plotH * (1 - frac.clamp(0.0, 1.0));
      return Offset(x, y);
    }

    for (final item in bySubject.entries) {
      final tint = subjectTint(item.key);
      final list = item.value;
      if (list.length > 1) {
        final path = Path();
        for (var i = 0; i < list.length; i++) {
          final p = pointFor(list[i].$1, list[i].$2.fraction ?? 0);
          if (i == 0) {
            path.moveTo(p.dx, p.dy);
          } else {
            path.lineTo(p.dx, p.dy);
          }
        }
        canvas.drawPath(
          path,
          Paint()
            ..color = tint
            ..strokeWidth = 2.2
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
      }
      for (final (idx, entry) in list) {
        final p = pointFor(idx, entry.fraction ?? 0);
        canvas.drawCircle(p, 4.5, Paint()..color = tint);
        final tp = TextPainter(
          text: TextSpan(
            text: entry.result,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();
        tp.paint(
          canvas,
          Offset((p.dx - tp.width / 2).clamp(leftPad, size.width - tp.width), p.dy - 18),
        );
      }
    }

    // X-axis date ticks (first, middle, last)
    final tickIndices = entries.length <= 3
        ? List.generate(entries.length, (i) => i)
        : [0, entries.length ~/ 2, entries.length - 1];
    for (final idx in tickIndices) {
      final p = pointFor(idx, 0);
      final label = DateFormat('M/d').format(entries[idx].date);
      final tp = TextPainter(
        text: TextSpan(text: label, style: TextStyle(fontSize: 10.5, color: mutedColor)),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset((p.dx - tp.width / 2).clamp(leftPad, size.width - tp.width), topPad + plotH + 6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GradeLineChartPainter old) =>
      old.entries != entries || old.textColor != textColor;
}

class AttendanceSummaryData {
  final int present;
  final int late;
  final int absent;
  final int unrecorded;

  const AttendanceSummaryData({
    required this.present,
    required this.late,
    required this.absent,
    required this.unrecorded,
  });

  int get recorded => present + late + absent;
  double? get rate => recorded > 0 ? (present + late) / recorded : null;

  static AttendanceSummaryData compute(
    List<RecordData> scheduleEvents, {
    RecordData? overview,
  }) {
    final sorted = [...scheduleEvents]
      ..sort((a, b) => string(b, 'lastSyncDate').compareTo(string(a, 'lastSyncDate')));
    final seen = <String>{};
    var p = 0, l = 0, a = 0, u = 0;
    for (final ev in sorted) {
      final key = string(ev, 'remoteIdentifier').isNotEmpty
          ? string(ev, 'remoteIdentifier')
          : '${string(ev, 'title')}|${string(ev, 'startDateText')}';
      if (!seen.add(key)) continue;
      switch (string(ev, 'attendanceStatus').toLowerCase()) {
        case 'present':
          p++;
        case 'late':
          l++;
        case 'absent':
          a++;
        default:
          u++;
      }
    }
    final localRecorded = p + l + a;
    final ovP = (overview?['present'] as num?)?.toInt() ??
        (overview?['presentCount'] as num?)?.toInt() ?? 0;
    final ovL = (overview?['late'] as num?)?.toInt() ??
        (overview?['lateCount'] as num?)?.toInt() ?? 0;
    final ovA = (overview?['absent'] as num?)?.toInt() ??
        (overview?['absentCount'] as num?)?.toInt() ?? 0;
    final ovU = (overview?['unrecorded'] as num?)?.toInt() ?? 0;
    final ovRecorded = ovP + ovL + ovA;
    if (ovRecorded > localRecorded) {
      return AttendanceSummaryData(present: ovP, late: ovL, absent: ovA, unrecorded: ovU);
    }
    return AttendanceSummaryData(present: p, late: l, absent: a, unrecorded: u);
  }
}
