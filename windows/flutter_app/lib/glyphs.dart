import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Portable paths drawn for this port; no Apple font or SF Symbols assets.
enum Glyph {
  home,
  tasks,
  courses,
  attendance,
  mail,
  sun,
  calendar,
  sparkles,
  sidebar,
  plus,
  search,
  bell,
  help,
  left,
  right,
  up,
  down,
  pin,
  unpin,
  edit,
  close,
  minimize,
  maximize,
  restore,
  check,
  checkCircle,
  checkSeal,
  trash,
  send,
  settings,
  profile,
  book,
  clock,
  sort,
  chat,
  extract,
  download,
  globe,
  brain,
  lock,
  shield,
  copy,
  share,
  stop,
  paperclip,
  folder,
  calendarClock,
  selectAll,
  palette,
  drive,
  refresh,
  record,
  film,
  listNumber,
  chartBar,
  chartLine,
  alertCircle,
  minusCircle,
}

class Mark extends StatelessWidget {
  const Mark(this.glyph, {super.key, this.size = 20, this.color});
  final Glyph glyph;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    widthFactor: 1,
    heightFactor: 1,
    child: CustomPaint(
      size: Size.square(size),
      painter: _Mark(
        glyph,
        color ??
            IconTheme.of(context).color ??
            Theme.of(context).colorScheme.onSurface,
      ),
    ),
  );
}

class _Mark extends CustomPainter {
  final Glyph glyph;
  final Color color;
  const _Mark(this.glyph, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.62
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = color;
    void line(double a, double b, double c, double d) =>
        canvas.drawLine(Offset(a, b), Offset(c, d), stroke);
    void circle(double x, double y, double r, [bool solid = false]) =>
        canvas.drawCircle(Offset(x, y), r, solid ? fill : stroke);
    void rect(double l, double t, double r, double b, [double radius = 2.2]) =>
        canvas.drawRRect(RRect.fromLTRBXY(l, t, r, b, radius, radius), stroke);
    void path(
      List<(double, double)> points, {
      bool close = false,
      bool solid = false,
    }) {
      final p = Path()..moveTo(points.first.$1, points.first.$2);
      for (final point in points.skip(1)) {
        p.lineTo(point.$1, point.$2);
      }
      if (close) p.close();
      canvas.drawPath(p, solid ? fill : stroke);
    }

    void spark(double x, double y, double r) => path(
      [
        (x, y - r),
        (x + r * .28, y - r * .28),
        (x + r, y),
        (x + r * .28, y + r * .28),
        (x, y + r),
        (x - r * .28, y + r * .28),
        (x - r, y),
        (x - r * .28, y - r * .28),
      ],
      close: true,
      solid: true,
    );
    switch (glyph) {
      case Glyph.minimize:
        line(5, 12, 19, 12);
      case Glyph.maximize:
        rect(5, 5, 19, 19, 1);
      case Glyph.restore:
        path([(9, 6), (9, 4), (20, 4), (20, 15), (18, 15)]);
        rect(4, 9, 15, 20, 1);
      case Glyph.home:
        path([(2, 11), (11.3, 3.2), (12.7, 3.2), (22, 11)]);
        path([
          (5, 9),
          (5, 21),
          (10, 21),
          (10, 15),
          (14, 15),
          (14, 21),
          (19, 21),
          (19, 9),
        ]);
        line(17.7, 4, 17.7, 7.5);
      case Glyph.tasks:
        circle(5, 6.4, 3, true);
        circle(5, 17.4, 3);
        final tick = Paint()
          ..color = Colors.white
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke;
        canvas.drawPath(
          Path()
            ..moveTo(3.65, 6.4)
            ..lineTo(4.65, 7.45)
            ..lineTo(6.45, 5.45),
          tick,
        );
        line(10.5, 6.4, 21.7, 6.4);
        line(10.5, 17.4, 21.7, 17.4);
      case Glyph.courses:
        rect(2.2, 5, 7.7, 21.1, 1.4);
        rect(8.9, 2.8, 14, 21.1, 1.4);
        path([
          (15.3, 5.6),
          (19.3, 4.7),
          (22.1, 20.3),
          (18.1, 21.2),
        ], close: true);
        line(4, 8.3, 5.9, 8.3);
        line(4, 17.8, 5.9, 17.8);
        line(10.3, 6, 12.4, 6);
        line(10.3, 17.8, 12.4, 17.8);
      case Glyph.attendance:
        circle(9.1, 6.8, 3.4);
        canvas.drawPath(
          Path()
            ..moveTo(2.4, 19.7)
            ..cubicTo(2.4, 14.2, 6, 12.9, 9.1, 12.9)
            ..quadraticBezierTo(11.1, 12.9, 12.2, 13.7)
            ..moveTo(2.4, 19.7)
            ..lineTo(11.1, 19.7),
          stroke,
        );
        circle(17.2, 17.1, 4.3);
        path([(17.2, 14.6), (17.2, 17.1), (19, 17.1)]);
      case Glyph.mail:
        rect(2, 4.7, 22, 19.3);
        path([(2.8, 6), (12, 13.9), (21.2, 6)]);
        line(9.5, 11.8, 3.5, 17.8);
        line(14.4, 11.9, 20.5, 17.8);
      case Glyph.sun:
        circle(12, 12, 4.25);
        for (final tuple in <(double, double, double, double)>[
          (12, 1.3, 12, 4.2),
          (12, 19.8, 12, 22.7),
          (1.3, 12, 4.2, 12),
          (19.8, 12, 22.7, 12),
          (4.35, 4.35, 6.25, 6.25),
          (17.75, 17.75, 19.65, 19.65),
          (4.35, 19.65, 6.25, 17.75),
          (17.75, 6.25, 19.65, 4.35),
        ]) {
          line(tuple.$1, tuple.$2, tuple.$3, tuple.$4);
        }
      case Glyph.calendar:
        rect(3.2, 3.9, 20.8, 21.2, 2.7);
        line(3.6, 8.3, 20.4, 8.3);
        for (final x in [7.3, 12.0, 16.7]) {
          for (final y in [12.0, 16.4]) {
            circle(x, y, 0.85, true);
          }
        }
      case Glyph.sparkles:
        spark(13.9, 14.4, 7);
        spark(5.4, 6.6, 3.6);
        spark(17.9, 3.8, 2.2);
      case Glyph.sidebar:
        rect(2.4, 4.3, 21.6, 19.7);
        line(8.9, 4.6, 8.9, 19.3);
        for (final y in [8.3, 11.1, 13.9]) {
          line(4.6, y, 6.5, y);
        }
      case Glyph.plus:
        line(12, 3.8, 12, 20.2);
        line(3.8, 12, 20.2, 12);
      case Glyph.search:
        circle(10.1, 10.1, 6);
        line(14.6, 14.6, 20.7, 20.7);
      case Glyph.bell:
        canvas.drawPath(
          Path()
            ..moveTo(4, 17.5)
            ..lineTo(20, 17.5)
            ..cubicTo(17.5, 15, 17.4, 13, 17.4, 9.7)
            ..cubicTo(17.4, 6.5, 15.2, 4.3, 12, 4.3)
            ..cubicTo(8.8, 4.3, 6.6, 6.5, 6.6, 9.7)
            ..cubicTo(6.6, 13, 6.5, 15, 4, 17.5)
            ..moveTo(10, 20.2)
            ..quadraticBezierTo(12, 22, 14, 20.2),
          stroke,
        );
      case Glyph.help:
        circle(12, 12, 9);
        canvas.drawPath(
          Path()
            ..moveTo(9, 9)
            ..cubicTo(9, 5.5, 15.6, 5.8, 15.6, 9.4)
            ..cubicTo(15.6, 11.9, 12, 11.5, 12, 14),
          stroke,
        );
        circle(12, 17, 0.95, true);
      case Glyph.left:
        path([(14.4, 5.5), (8, 12), (14.4, 18.5)]);
      case Glyph.right:
        path([(9.6, 5.5), (16, 12), (9.6, 18.5)]);
      case Glyph.up:
        path([(5.5, 14.6), (12, 8.2), (18.5, 14.6)]);
      case Glyph.down:
        path([(5.5, 9.4), (12, 15.8), (18.5, 9.4)]);
      case Glyph.pin:
      case Glyph.unpin:
        path([
          (15, 3),
          (21, 9),
          (17, 11),
          (15, 16),
          (8, 9),
          (13, 7),
        ], close: true);
        line(9.3, 14.7, 3.5, 20.5);
        if (glyph == Glyph.unpin) line(3, 3, 21, 21);
      case Glyph.edit:
        rect(3, 5, 18, 21);
        path([
          (8, 15.6),
          (9.1, 12),
          (18.9, 2.4),
          (21.7, 5.2),
          (12, 14.9),
        ], close: true);
      case Glyph.close:
        line(5.7, 5.7, 18.3, 18.3);
        line(18.3, 5.7, 5.7, 18.3);
      case Glyph.check:
        path([(4.5, 12), (9.3, 16.7), (20.5, 5.7)]);
      case Glyph.checkCircle:
        circle(12, 12, 9.5, true);
        final innerCheck = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawPath(
          Path()
            ..moveTo(7.8, 12.2)
            ..lineTo(10.8, 15.2)
            ..lineTo(16.4, 9.2),
          innerCheck,
        );
      case Glyph.checkSeal:
        final seal = Path();
        const lobes = 10;
        for (var i = 0; i < lobes * 2; i++) {
          final r = i.isEven ? 9.8 : 7.9;
          final angle = (i * math.pi) / lobes - math.pi / 2;
          final px = 12 + r * math.cos(angle);
          final py = 12 + r * math.sin(angle);
          if (i == 0) {
            seal.moveTo(px, py);
          } else {
            seal.lineTo(px, py);
          }
        }
        seal.close();
        canvas.drawPath(seal, fill);
        final sealCheck = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.9
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        canvas.drawPath(
          Path()
            ..moveTo(8.3, 12.2)
            ..lineTo(11.0, 14.9)
            ..lineTo(15.9, 9.4),
          sealCheck,
        );
      case Glyph.trash:
        line(4, 6, 20, 6);
        path([(7, 6), (8, 21), (16, 21), (17, 6)]);
        path([(9, 5.7), (9.5, 3), (14.5, 3), (15, 5.7)]);
        line(10, 9, 10, 17);
        line(14, 9, 14, 17);
      case Glyph.send:
        path([(4, 11.4), (21, 3), (13.1, 20.5), (10.4, 13.7)], close: true);
        line(10.4, 13.7, 21, 3);
      case Glyph.settings:
        for (final y in [5.7, 12.0, 18.3]) {
          line(3, y, 21, y);
        }
        circle(8, 5.7, 2, true);
        circle(15.7, 12, 2, true);
        circle(10.3, 18.3, 2, true);
      case Glyph.profile:
        circle(12, 12, 9.2);
        circle(12, 9.1, 3);
        canvas.drawPath(
          Path()
            ..moveTo(6.2, 18)
            ..quadraticBezierTo(12, 11, 17.8, 18),
          stroke,
        );
      case Glyph.book:
        rect(4, 3, 20, 21);
        line(7.3, 3.4, 7.3, 20.5);
        line(10.5, 8, 17, 8);
        line(10.5, 11, 15.5, 11);
      case Glyph.clock:
        circle(12, 12, 9.2);
        path([(12, 6.5), (12, 12), (16, 14.3)]);
      case Glyph.sort:
        line(6, 6, 20, 6);
        line(6, 12, 16, 12);
        line(6, 18, 12, 18);
      case Glyph.chat:
        path([
          (4, 5),
          (20, 5),
          (20, 17),
          (10, 17),
          (5, 21),
          (5, 17),
          (4, 17),
        ], close: true);
        line(8, 9, 16, 9);
        line(8, 12, 14, 12);
      case Glyph.extract:
        path([(16, 10), (16, 3), (5, 3), (5, 21), (12, 21)]);
        line(8, 7, 13, 7);
        line(8, 10, 13, 10);
        circle(15.4, 15.3, 3.8);
        line(18.2, 18.1, 21, 21);
      case Glyph.download:
        line(12, 3, 12, 15);
        path([(7, 10), (12, 15), (17, 10)]);
        path([(4, 16), (4, 21), (20, 21), (20, 16)]);
      case Glyph.globe:
        circle(12, 12, 9);
        line(3.5, 12, 20.5, 12);
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(12, 12), width: 8.5, height: 18),
          stroke,
        );
      case Glyph.brain:
        canvas.drawPath(
          Path()
            ..moveTo(12, 5.5)
            ..cubicTo(8, 5.5, 5.5, 8.2, 5.5, 11.4)
            ..cubicTo(4.2, 12.4, 4.4, 15.2, 6.2, 16.2)
            ..cubicTo(6.4, 18.6, 8.8, 19.6, 11, 18.8)
            ..lineTo(11, 5.8),
          stroke,
        );
        canvas.drawPath(
          Path()
            ..moveTo(12, 5.5)
            ..cubicTo(16, 5.5, 18.5, 8.2, 18.5, 11.4)
            ..cubicTo(19.8, 12.4, 19.6, 15.2, 17.8, 16.2)
            ..cubicTo(17.6, 18.6, 15.2, 19.6, 13, 18.8)
            ..lineTo(13, 5.8),
          stroke,
        );
      case Glyph.lock:
        rect(5.5, 10.5, 18.5, 20.5, 2.2);
        canvas.drawPath(
          Path()
            ..moveTo(8.5, 10.5)
            ..lineTo(8.5, 7.5)
            ..cubicTo(8.5, 4.8, 15.5, 4.8, 15.5, 7.5)
            ..lineTo(15.5, 10.5),
          stroke,
        );
      case Glyph.shield:
        path([
          (12, 3),
          (19.2, 6),
          (19.2, 11.8),
          (12, 20.8),
          (4.8, 11.8),
          (4.8, 6),
        ], close: true);
      case Glyph.copy:
        rect(8.5, 8.5, 19.5, 20.5, 2);
        path([(15.5, 8.5), (15.5, 4.5), (4.5, 4.5), (4.5, 16.5), (8.5, 16.5)]);
      case Glyph.share:
        line(12, 14.5, 12, 3.8);
        path([(8, 7.5), (12, 3.8), (16, 7.5)]);
        path([(5, 13), (5, 20), (19, 20), (19, 13)]);
      case Glyph.stop:
        canvas.drawRRect(
          RRect.fromLTRBXY(7, 7, 17, 17, 2.4, 2.4),
          fill,
        );
      case Glyph.paperclip:
        canvas.drawPath(
          Path()
            ..moveTo(16.5, 8.5)
            ..lineTo(10, 15)
            ..cubicTo(8.5, 16.5, 6.2, 14.2, 7.7, 12.7)
            ..lineTo(14.8, 5.6)
            ..cubicTo(17.2, 3.2, 20.8, 6.8, 18.4, 9.2)
            ..lineTo(10.8, 16.8)
            ..cubicTo(7.4, 20.2, 2.4, 15.2, 5.8, 11.8)
            ..lineTo(12, 5.6),
          stroke,
        );
      case Glyph.folder:
        path([
          (3, 6),
          (9.5, 6),
          (11.5, 8.5),
          (21, 8.5),
          (21, 19),
          (3, 19),
        ], close: true);
      case Glyph.calendarClock:
        rect(3.2, 4.2, 20.8, 20.8, 2.4);
        line(3.6, 8.5, 20.4, 8.5);
        path([(12, 12), (12, 15.2), (14.5, 16.6)]);
      case Glyph.selectAll:
        line(4.5, 6.5, 7.2, 9.2);
        line(7.2, 9.2, 10.5, 4.8);
        line(12.8, 7, 20.5, 7);
        line(4.5, 15.5, 7.2, 18.2);
        line(7.2, 18.2, 10.5, 13.8);
        line(12.8, 16, 20.5, 16);
      case Glyph.palette:
        canvas.drawPath(
          Path()
            ..moveTo(12, 3.2)
            ..cubicTo(17.1, 3.2, 20.8, 6.8, 20.8, 11.4)
            ..cubicTo(20.8, 13.7, 19.3, 15.1, 17.2, 15.1)
            ..lineTo(15.2, 15.1)
            ..cubicTo(14.1, 15.1, 13.5, 16, 13.8, 17)
            ..cubicTo(14.2, 18.4, 13.4, 20.6, 11.5, 20.6)
            ..cubicTo(6.7, 20.6, 3.2, 16.9, 3.2, 11.9)
            ..cubicTo(3.2, 6.9, 7.1, 3.2, 12, 3.2),
          stroke,
        );
        circle(8.2, 10.2, 1.1, true);
        circle(11.4, 7.5, 1.1, true);
        circle(15.2, 8.6, 1.1, true);
        circle(16.8, 11.7, 1.1, true);
      case Glyph.drive:
        rect(3.5, 7, 20.5, 17, 2.6);
        line(4.5, 13.2, 19.5, 13.2);
        circle(16.6, 15.1, 1.0, true);
      case Glyph.refresh:
        // macOS arrow.triangle.2.circlepath style
        canvas.drawArc(
          const Rect.fromLTRB(4.4, 4.4, 19.6, 19.6),
          -2.65,
          2.25,
          false,
          stroke,
        );
        path([(15.4, 3.8), (18.7, 7.0), (14.4, 8.3)]);
        canvas.drawArc(
          const Rect.fromLTRB(4.4, 4.4, 19.6, 19.6),
          0.49,
          2.25,
          false,
          stroke,
        );
        path([(8.6, 20.2), (5.3, 17.0), (9.6, 15.7)]);
      case Glyph.record:
        circle(12, 12, 8.2);
        circle(12, 12, 3.6, true);
      case Glyph.film:
        rect(3.5, 5, 20.5, 19, 2.5);
        line(7.5, 5, 7.5, 19);
        line(16.5, 5, 16.5, 19);
        line(3.5, 12, 20.5, 12);
      case Glyph.listNumber:
        circle(5.0, 6.5, 1.2, true);
        line(9.0, 6.5, 20.5, 6.5);
        circle(5.0, 12.0, 1.2, true);
        line(9.0, 12.0, 20.5, 12.0);
        circle(5.0, 17.5, 1.2, true);
        line(9.0, 17.5, 20.5, 17.5);
      case Glyph.chartBar:
        canvas.drawRRect(RRect.fromLTRBXY(4.2, 12.2, 8.0, 19.6, 1.1, 1.1), fill);
        canvas.drawRRect(RRect.fromLTRBXY(10.1, 5.2, 13.9, 19.6, 1.1, 1.1), fill);
        canvas.drawRRect(RRect.fromLTRBXY(16.0, 8.6, 19.8, 19.6, 1.1, 1.1), fill);
      case Glyph.chartLine:
        path([(4, 4.5), (4, 19.5), (20.5, 19.5)]);
        path([(6.4, 15.6), (10.5, 10.6), (14.4, 13.0), (19.5, 6.8)]);
        circle(6.4, 15.6, 1.3, true);
        circle(10.5, 10.6, 1.3, true);
        circle(14.4, 13.0, 1.3, true);
        circle(19.5, 6.8, 1.3, true);
      case Glyph.alertCircle:
        circle(12, 12, 9.2);
        line(12, 7.4, 12, 13.0);
        circle(12, 16.4, 1.0, true);
      case Glyph.minusCircle:
        circle(12, 12, 9.2);
        line(7.8, 12, 16.2, 12);
    }
  }

  @override
  bool shouldRepaint(covariant _Mark oldDelegate) =>
      oldDelegate.glyph != glyph || oldDelegate.color != color;
}
