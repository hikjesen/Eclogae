import 'dart:math' as math;
import 'dart:ui';

const _leafWidth = 156.0;
const _paperHeight = 450.0;
const _leafCount = 8;
const _leafRect = Rect.fromLTWH(0, 0, _leafWidth, _paperHeight);

// The composition is drawn in the coordinates of the uncreased sheet.
// Every face sees a different window of this same ink.
final _ink = Path()
  ..moveTo(-18, 331)
  ..cubicTo(115, 348, 173, 301, 244, 192)
  ..cubicTo(303, 102, 362, 30, 461, 24)
  ..cubicTo(565, 18, 618, 88, 677, 192)
  ..lineTo(747, 315)
  ..cubicTo(767, 350, 801, 343, 827, 307)
  ..lineTo(1002, 65)
  ..cubicTo(1086, -49, 1210, -19, 1280, 65)
  ..lineTo(1280, 207)
  ..cubicTo(1185, 112, 1130, 115, 1059, 210)
  ..lineTo(934, 383)
  ..cubicTo(878, 460, 788, 458, 730, 396)
  ..lineTo(564, 220)
  ..cubicTo(498, 147, 446, 158, 400, 225)
  ..lineTo(312, 347)
  ..cubicTo(239, 449, 120, 448, -18, 405)
  ..close();

void paintPaperScore(Canvas canvas, Size size, double t) {
  final wide = size.width > size.height;
  final scale = math.min(size.width, size.height) * (wide ? .88 : 1) / 630;
  const rotation = -math.pi / 6;
  const u = Offset(.866025403784, -.5);
  const v = Offset(.5, .866025403784);
  const lift = Offset(-.06, -.6);
  final across = v * (.88 * scale);
  final center = wide ? Offset(size.width * .36 + 435 * scale, size.height * .66) : Offset(size.width * .55, size.height * .67);

  // Each pair hinges at its ridge, with the intervening valleys on the
  // table. Material lengths stay constant throughout the unfolding.
  const starts = [.18, 0.0, .10, .29];
  const initial = [65.0, 61.0, 69.0, 62.0];
  const opened = [25.0, 31.0, 20.0, 28.0];
  final distances = <double>[0];
  final elevations = <double>[0];
  final angles = <double>[];
  for (var i = 0; i < 4; i++) {
    final p = ((t - starts[i]) / .57).clamp(0.0, 1.0).toDouble();
    final ease = p * p * (3 - 2 * p);
    final degrees = initial[i] + (opened[i] - initial[i]) * ease - 2.8 * math.sin(math.pi * p) * ease * ease;
    final angle = degrees * math.pi / 180;
    angles.add(angle);
    final run = _leafWidth * math.cos(angle);
    distances.add(distances.last + run);
    distances.add(distances.last + run);
    elevations.add(_leafWidth * math.sin(angle));
    elevations.add(0);
  }

  final tops = <Offset>[];
  final shadows = <Offset>[];
  for (var i = 0; i <= _leafCount; i++) {
    final foot = center + u * ((distances[i] - distances[4]) * scale) - across * (_paperHeight / 2);
    final height = elevations[i] * scale;
    tops.add(foot + lift * height);
    shadows.add(foot + Offset(2 * scale + .40 * height, 2.5 * scale + .22 * height));
  }
  final bottom = across * _paperHeight;

  // Project the sheet onto the tabletop, then give the valley contacts a
  // tighter shadow than the raised ridges.
  final shadow = Path()..moveTo(shadows.first.dx, shadows.first.dy);
  for (final point in shadows.skip(1)) {
    shadow.lineTo(point.dx, point.dy);
  }
  for (final point in shadows.reversed) {
    final p = point + bottom;
    shadow.lineTo(p.dx, p.dy);
  }
  shadow.close();
  canvas.drawPath(
    shadow,
    Paint()
      ..color = const Color(0x37634A34)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 13 * scale),
  );
  canvas.drawPath(
    shadow,
    Paint()
      ..color = const Color(0x1B634A34)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3.5 * scale),
  );

  final contact = Paint()
    ..color = const Color(0x50604A33)
    ..strokeWidth = 2 * scale
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 * scale);
  for (var i = 0; i <= _leafCount; i += 2) {
    final p = tops[i] + Offset(1.8 * scale, 1.8 * scale);
    canvas.drawLine(p, p + bottom, contact);
  }

  // A narrow exposed thickness on the long cut edge.
  final edge = Paint()..color = const Color(0xFFC0A78A);
  final thickness = Offset(.6 * scale, 1.7 * scale);
  for (var i = 0; i < _leafCount; i++) {
    final a = tops[i] + bottom;
    final b = tops[i + 1] + bottom;
    canvas.drawPath(
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(b.dx + thickness.dx, b.dy + thickness.dy)
        ..lineTo(a.dx + thickness.dx, a.dy + thickness.dy)
        ..close(),
      edge,
    );
  }

  for (var i = 0; i < _leafCount; i++) {
    final uphill = i.isEven;
    final slant = math.sin(angles[i ~/ 2]);
    final shade = slant * (uphill ? .22 : 1);
    final lightPaper = Color.lerp(const Color(0xFFFFF9EB), const Color(0xFFE4D5BC), shade)!;
    final darkPaper = Color.lerp(const Color(0xFFF4EBDC), const Color(0xFFCDB99D), shade)!;
    final red = Color.lerp(const Color(0xFFD54B32), const Color(0xFFA53E2E), shade * .76)!;
    final graphite = Color.lerp(const Color(0xFF423D39), const Color(0xFF524637), shade)!;
    final cobalt = Color.lerp(const Color(0xFF315AAE), const Color(0xFF30457E), shade)!;

    // An affine projection of this individual panel. In the sheet's
    // rotated reference frame its transverse axis stays unchanged.
    final projected = (tops[i + 1] - tops[i]) / _leafWidth;
    final dx = projected.dx * u.dx + projected.dy * u.dy;
    final dy = projected.dx * v.dx + projected.dy * v.dy;
    canvas.save();
    canvas.translate(tops[i].dx, tops[i].dy);
    canvas.rotate(rotation);
    canvas.skew(0, dy / dx);
    canvas.scale(dx, across.distance);
    canvas.clipRect(_leafRect);
    canvas.drawRect(_leafRect, Paint()..shader = Gradient.linear(const Offset(0, 0), const Offset(_leafWidth, 0), uphill ? [darkPaper, lightPaper] : [lightPaper, darkPaper]));

    canvas.save();
    canvas.translate(-i * _leafWidth, 0);
    canvas.drawPath(_ink, Paint()..color = red);
    if (i >= 2 && i <= 4) _drawRhythm(canvas, graphite);
    if (i == 1 || i == 4 || i == 5) _drawRegistration(canvas, cobalt);
    canvas.restore();

    // Sparse fibers are fixed to the panel and shaded by the fold. No
    // screen-space noise shifts across the printed surface.
    final random = math.Random(71 + i);
    final fiber = Paint()
      ..color = const Color(0x17755B42)
      ..strokeWidth = .65;
    final speck = Paint()..color = const Color(0x39FFF6DD);
    for (var j = 0; j < 42; j++) {
      final x = random.nextDouble() * _leafWidth;
      final y = random.nextDouble() * _paperHeight;
      final length = .7 + random.nextDouble() * 2;
      canvas.drawLine(Offset(x, y), Offset(x + length, y + .25), fiber);
      canvas.drawCircle(Offset(x + 4, y + 3), .35, speck);
    }

    // Ridge and valley shading cross the ink, modelling the actual fold
    // rather than outlining each printed shape independently.
    final creaseInk = uphill ? const Color(0x31846647) : const Color(0x29FFF9E8);
    final crease = Paint()..shader = Gradient.linear(const Offset(0, 0), const Offset(5.5, 0), [creaseInk, const Color(0x00846647)]);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 5.5, _paperHeight), crease);
    canvas.restore();
  }

  final ridge = Paint()
    ..strokeWidth = .85 * scale
    ..color = const Color(0xA9FFF7E9);
  final valley = Paint()
    ..strokeWidth = .72 * scale
    ..color = const Color(0x557D654F);
  for (var i = 1; i < _leafCount; i++) {
    canvas.drawLine(tops[i], tops[i] + bottom, i.isEven ? valley : ridge);
  }
  // The very fine cut edges keep the paper distinct from its warm ground.
  final cutEdge = Paint()
    ..color = const Color(0x677D694F)
    ..strokeWidth = .6 * scale;
  for (var i = 0; i < _leafCount; i++) {
    canvas.drawLine(tops[i], tops[i + 1], cutEdge);
  }
  canvas.drawLine(tops.first, tops.first + bottom, cutEdge);
  canvas.drawLine(tops.last, tops.last + bottom, cutEdge);
}

void _drawRhythm(Canvas canvas, Color graphite) {
  final line = Paint()
    ..color = graphite.withValues(alpha: .77)
    ..strokeWidth = 1
    ..style = PaintingStyle.stroke;
  final solid = Paint()..color = graphite;

  // An original phrase printed low on the sheet, spanning several folds.
  for (var j = 0; j < 5; j++) {
    final y = 350.0 + j * 12;
    canvas.drawLine(Offset(338, y), Offset(704, y), line);
  }
  for (final x in [338.0, 487.0, 631.0, 704.0]) {
    canvas.drawLine(Offset(x, 350), Offset(x, 398), line);
  }
  const notes = [Offset(367, 386), Offset(405, 374), Offset(448, 368), Offset(509, 392), Offset(548, 386), Offset(588, 374), Offset(655, 368), Offset(681, 380)];
  const stemTops = [350.0, 345.0, 339.0, 357.0, 352.0, 341.0, 337.0, 345.0];
  for (var j = 0; j < notes.length; j++) {
    final point = notes[j];
    canvas.save();
    canvas.translate(point.dx, point.dy);
    canvas.rotate(-.35);
    canvas.drawOval(const Rect.fromLTWH(-6.4, -3.6, 12.8, 7.2), solid);
    canvas.restore();
    canvas.drawLine(point + const Offset(5.2, -1), Offset(point.dx + 5.2, stemTops[j]), line);
  }
  final beam = Paint()
    ..color = graphite
    ..strokeWidth = 3.5;
  canvas.drawLine(const Offset(410.2, 345), const Offset(453.2, 339), beam);
  canvas.drawLine(const Offset(514.2, 357), const Offset(593.2, 341), beam);
  canvas.drawLine(const Offset(553.2, 352.5), const Offset(593.2, 345.5), beam);
  canvas.drawCircle(const Offset(379, 386), 1.7, solid);
  canvas.drawPath(
    Path()
      ..moveTo(365, 337)
      ..cubicTo(389, 320, 423, 314, 448, 326),
    line,
  );
  canvas.drawPath(
    Path()
      ..moveTo(508, 409)
      ..quadraticBezierTo(552, 430, 588, 412),
    line,
  );
  canvas.drawPath(
    Path()
      ..moveTo(657, 326)
      ..lineTo(672, 321)
      ..lineTo(687, 326),
    line,
  );
}

void _drawRegistration(Canvas canvas, Color cobalt) {
  // A few editorial/registration details, no words or glyphs.
  final blueLine = Paint()
    ..color = cobalt
    ..strokeWidth = 1.35;
  final blue = Paint()..color = cobalt;
  for (final p in [const Offset(210, 56), const Offset(742, 92)]) {
    canvas.drawCircle(
      p,
      6.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = cobalt,
    );
    canvas.drawLine(p - const Offset(10, 0), p + const Offset(10, 0), blueLine);
    canvas.drawLine(p - const Offset(0, 10), p + const Offset(0, 10), blueLine);
  }
  canvas.drawRect(const Rect.fromLTWH(755, 90, 15, 4), blue);
  canvas.drawLine(const Offset(772, 92), const Offset(789, 92), blueLine);
}
