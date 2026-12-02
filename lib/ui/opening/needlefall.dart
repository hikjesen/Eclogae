import 'dart:math' as math;
import 'dart:ui';

/// A lacquer master under a cutting head, seen straight down.
void paintNeedlefall(Canvas canvas, Size size, double t) {
  final landscape = size.width > size.height;
  final radius = landscape ? math.min(size.height * .92, size.width * .48) : math.min(size.width * .83, size.height * .51);
  final center = Offset(size.width * (landscape ? .82 : .76), size.height * (landscape ? .49 : .36));

  final approach = _ease(t / .36);
  final travel = _ease((t - .36) / .49);
  final seated = _ease((t - .32) / .08);
  final flash = seated * (1 - _ease((t - .42) / .20));
  // Shorter portrait screens need a shallower entry so the cartridge is
  // already in view at the beginning, not hidden behind the top crop.
  final widening = ((size.width / size.height - .47) / .17).clamp(0.0, 1.0);
  final entry = landscape ? -2.87 : -2.29 - .57 * widening;
  final angle = entry - .15 * approach + .11 * travel;
  final track = .94 - .067 * approach - .17 * travel;
  final contact = center + Offset.fromDirection(angle, track * radius);
  final rotation = .14 + 1.35 * _ease((t - .33) / .67);
  final elevation = radius * (.107 * (1 - approach));
  final lacquer = Paint();

  // The large disc is deliberately cropped on two sides; its shadow and
  // machined rim give it weight even before the needle arrives.
  canvas.save();
  canvas.translate(center.dx, center.dy);
  final origin = Offset.zero;
  final shadowCenter = Offset(-radius * .015, radius * .025);
  canvas.drawCircle(
    shadowCenter,
    radius * 1.085,
    lacquer..shader = Gradient.radial(shadowCenter, radius * 1.085, const [Color(0xAA030A09), Color(0x85030A09), Color(0x00030A09)], const [0, .89, 1]),
  );

  canvas.drawCircle(
    origin,
    radius,
    lacquer
      ..shader = Gradient.radial(
        origin,
        radius,
        const [Color(0xFF152423), Color(0xFF222E2D), Color(0xFF151E1D), Color(0xFF263534), Color(0xFF465350), Color(0xFF182120), Color(0xFF6D7973), Color(0xFF152220)],
        const [0, .37, .77, .955, .977, .984, .994, 1],
      ),
  );

  // Oblique silver-green reflections on the lacquer. The broad, quiet
  // lobe is stationary in spirit; the brighter fan follows the contact.
  canvas.save();
  canvas.rotate(angle + .12);
  canvas.drawCircle(
    origin,
    radius * .989,
    lacquer
      ..shader = Gradient.sweep(
        origin,
        const [Color(0x377DA69C), Color(0x14748E87), Color(0x006D9388), Color(0x1B8FAAA0), Color(0x0595B6AC), Color(0x006D9388), Color(0x177C9D91), Color(0x377DA69C)],
        const [0, .043, .105, .46, .61, .87, .968, 1],
      ),
  );
  canvas.restore();

  // Each recorded band has its own closely spaced grooves and a smooth
  // separator. Dark incisions and an offset specular edge read as relief.
  final grooves = Path();
  final edges = Path();
  const bands = <(double, double, double)>[(.390, .478, .0041), (.493, .601, .0038), (.614, .741, .0046), (.753, .863, .0040), (.879, .970, .0044)];
  for (final (first, last, spacing) in bands) {
    for (var f = first; f < last; f += spacing) {
      grooves.addOval(Rect.fromCircle(center: origin, radius: f * radius));
      edges.addOval(Rect.fromCircle(center: origin, radius: (f + .0016) * radius));
    }
  }
  final grooveStroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(.43, radius * .0015)
    ..color = const Color(0xD5000908);
  canvas.drawPath(grooves, grooveStroke);
  canvas.save();
  canvas.rotate(angle + .035);
  canvas.drawPath(
    edges,
    grooveStroke
      ..strokeWidth = math.max(.38, radius * .00125)
      ..shader = Gradient.sweep(
        origin,
        const [Color(0xC1C5DED2), Color(0x27596F67), Color(0x0F899188), Color(0x807B9C91), Color(0x1F647C71), Color(0x100D1715), Color(0x4579978B), Color(0xC1C5DED2)],
        const [0, .027, .21, .53, .65, .83, .968, 1],
      ),
  );
  canvas.restore();

  final rim = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = radius * .0026
    ..shader = Gradient.sweep(
      origin,
      const [Color(0x22000000), Color(0xA6ADC0B7), Color(0x245A7870), Color(0xCC020B0A), Color(0x637B9B8D), Color(0x22000000)],
      const [0, .15, .37, .66, .84, 1],
    );
  for (final f in [.376, .483, .606, .747, .869, .974, .988]) {
    canvas.drawCircle(origin, f * radius, rim);
  }

  // Selected grooves catch a short silver/mint reflection as the stylus
  // advances. The length varies so the fan never resembles a hard stripe.
  final glint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(.35, radius * .0014)
    ..shader = Gradient.sweep(
      origin,
      const [Color(0x00B5D5C8), Color(0xFFC1DDD1), Color(0x00B2D6CA)],
      const [0, .48, 1],
      TileMode.clamp,
      angle + math.pi * 2 - .15,
      angle + math.pi * 2 + .12,
    );
  for (var i = 0; i < 46; i++) {
    final f = .426 + i * .0118;
    final breath = .5 + .5 * math.sin(i * 2.63 + rotation * 2.2);
    final local = .10 + .16 * breath;
    glint.color = const Color(0xFFFFFFFF).withValues(alpha: (.20 + .45 * breath) * (.64 + .36 * seated));
    canvas.drawArc(Rect.fromCircle(center: origin, radius: f * radius), angle - local * .56, local, false, glint);
  }

  canvas.save();
  canvas.rotate(rotation);
  // Smooth run-out area with a genuine continuous spiral into the label.
  final runout = Path();
  for (var i = 0; i <= 180; i++) {
    final p = i / 180;
    final point = Offset.fromDirection(p * math.pi * 4.4, radius * (.372 - .036 * p));
    if (i == 0) {
      runout.moveTo(point.dx, point.dy);
    } else {
      runout.lineTo(point.dx, point.dy);
    }
  }
  canvas.drawPath(
    runout,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(.65, radius * .0025)
      ..color = const Color(0xA5040C0B),
  );
  canvas.translate(radius * .0018, radius * .0009);
  canvas.drawPath(
    runout,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(.35, radius * .001)
      ..color = const Color(0x58879E92),
  );
  canvas.restore();

  _paintLabel(canvas, radius, rotation);
  canvas.restore();

  if (seated > 0) {
    // A brief contact glint, followed by a much smaller seated reflection.
    final glow = radius * (.023 + .039 * flash);
    canvas.drawCircle(
      contact,
      glow,
      Paint()
        ..shader = Gradient.radial(
          contact,
          glow,
          [const Color(0xFFF1DDAB).withValues(alpha: .90 * seated), const Color(0xFFB9D6C3).withValues(alpha: .27 * seated), const Color(0x00AECDBE)],
          const [0, .16, 1],
        ),
    );
  }

  final pivot = Offset(size.width * 1.11, -size.height * (landscape ? .25 : .065 + .15 * widening));
  final head = contact - Offset(0, elevation);
  final heading = (pivot - head).direction;
  final length = (pivot - head).distance / radius + .18;
  canvas.save();
  canvas.translate(head.dx, head.dy);
  canvas.rotate(heading);
  canvas.scale(radius);
  _paintPickup(canvas, length, elevation / radius);
  canvas.restore();
}

double _ease(double t) {
  final p = t.clamp(0.0, 1.0);
  return p * p * (3 - 2 * p);
}

void _paintLabel(Canvas canvas, double r, double rotation) {
  final p = Paint();
  canvas.drawCircle(
    Offset.zero,
    r * .331,
    p..shader = Gradient.radial(Offset.zero, r * .331, const [Color(0xFF20312D), Color(0xFF172622), Color(0xFF607C71), Color(0xFF14211E)], const [0, .955, .980, 1]),
  );
  canvas.drawCircle(
    Offset.zero,
    r * .320,
    p
      ..shader = Gradient.linear(
        Offset(-r * .25, -r * .31),
        Offset(r * .27, r * .29),
        const [Color(0xFF8CAEA0), Color(0xFF618B7E), Color(0xFF416E64), Color(0xFF295149), Color(0xFF416F64)],
        const [0, .19, .49, .81, 1],
      ),
  );
  // Thin engraved borders in the jade enamel.
  final etching = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = r * .0018
    ..shader = Gradient.linear(Offset(-r * .30, -r * .30), Offset(r * .30, r * .30), const [Color(0x9EDCE5CC), Color(0x32355449), Color(0xB5AFC4AD)], const [0, .52, 1]);
  canvas.drawCircle(Offset.zero, r * .303, etching);
  canvas.drawCircle(Offset.zero, r * .296, etching..strokeWidth = r * .00095);

  // An understated die-stamped, asymmetrical pressing mark.
  canvas.save();
  canvas.rotate(rotation);
  canvas.translate(0, r * .158);
  canvas.scale(r);
  final stamp = Path()
    ..moveTo(-.057, .024)
    ..cubicTo(-.058, -.020, -.024, -.046, .032, -.049)
    ..cubicTo(.013, -.013, -.014, .017, -.057, .024)
    ..moveTo(-.015, .042)
    ..cubicTo(-.010, .008, .018, -.009, .059, -.009)
    ..cubicTo(.049, .017, .021, .043, -.015, .042)
    ..moveTo(-.061, .045)
    ..quadraticBezierTo(-.015, .009, .025, -.033);
  final stampPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = .0041
    ..color = const Color(0x82303E32);
  canvas.translate(.0018, .0027);
  canvas.drawPath(stamp, stampPaint);
  canvas.translate(-.0018, -.0027);
  canvas.drawPath(stamp, stampPaint..color = const Color(0xCCDFDCB5));
  canvas.restore();

  // Turned, lightly brushed brass/silver adapter and a central spindle.
  canvas.drawCircle(
    Offset(0, r * .004),
    r * .086,
    p..shader = Gradient.radial(Offset(0, r * .004), r * .086, const [Color(0xFF283E34), Color(0xC4173931), Color(0x002E5147)], const [0, .73, 1]),
  );
  canvas.drawCircle(
    Offset.zero,
    r * .078,
    p
      ..shader = Gradient.sweep(
        Offset.zero,
        const [Color(0xFF697F72), Color(0xFF9EAE9C), Color(0xFF304D44), Color(0xFF9BAFA0), Color(0xFFE1E1C1), Color(0xFF6A8275)],
        const [0, .20, .43, .62, .81, 1],
      ),
  );
  final machining = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = r * .0011
    ..color = const Color(0x6A263A32);
  for (final f in [.069, .061, .053, .044]) {
    canvas.drawCircle(Offset.zero, r * f, machining);
  }
  canvas.drawCircle(
    Offset.zero,
    r * .041,
    p
      ..shader = Gradient.linear(
        Offset(-r * .030, -r * .036),
        Offset(r * .030, r * .036),
        const [Color(0xFFE2E8D1), Color(0xFF82988C), Color(0xFF425C51), Color(0xFFBFC8B4)],
        const [0, .32, .75, 1],
      ),
  );
  canvas.drawCircle(
    Offset.zero,
    r * .028,
    p
      ..shader = null
      ..color = const Color(0xFF182721),
  );
  canvas.drawCircle(Offset(-r * .003, -r * .004), r * .012, p..color = const Color(0xFF090F0D));
}

// Local coordinates are measured in record radii, with +x aimed at the pivot.
void _paintPickup(Canvas canvas, double length, double lift) {
  final p = Paint();
  final shaft = Path()
    ..moveTo(.228, 0)
    ..lineTo(length, 0);
  final housing = Path()
    ..moveTo(.064, -.026)
    ..lineTo(.101, -.062)
    ..lineTo(.235, -.062)
    ..lineTo(.275, -.038)
    ..lineTo(.275, .039)
    ..lineTo(.238, .062)
    ..lineTo(.101, .062)
    ..lineTo(.064, .030)
    ..close();

  // The cast shadow closes up during the approach, independent from glow.
  canvas.save();
  canvas.translate(-.011 - lift * .22, .024 + lift * .73);
  canvas.drawPath(
    shaft,
    p
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .098 + lift * .13
      ..color = const Color(0x30060C0B),
  );
  canvas.drawPath(
    shaft,
    p
      ..strokeWidth = .075 + lift * .05
      ..color = const Color(0x45060C0B),
  );
  canvas.drawPath(
    housing,
    p
      ..style = PaintingStyle.fill
      ..color = const Color(0x79040A09),
  );
  canvas.restore();

  // Cross-section of the arm has two hard reflection edges and darker
  // undersides. It continues out of frame rather than floating over the disc.
  canvas.drawRect(
    Rect.fromLTRB(.218, -.033, length, .033),
    p
      ..color = const Color(0xFFFFFFFF)
      ..shader = Gradient.linear(
        const Offset(0, -.033),
        const Offset(0, .033),
        const [Color(0xFF223431), Color(0xFF8BA29B), Color(0xFFD0DAD0), Color(0xFF98AFA6), Color(0xFF60766E), Color(0xFF293F38), Color(0xFF162823)],
        const [0, .09, .23, .34, .58, .86, 1],
      ),
  );

  final brushed = Paint()
    ..strokeWidth = .00085
    ..color = const Color(0x50627369);
  for (var i = 0; i < 20; i++) {
    final y = -.027 + i * .0028;
    canvas.drawLine(Offset(.278, y), Offset(length, y), brushed);
  }

  // A slim lock collar on the arm and visible chamfered cartridge surfaces.
  canvas.drawRRect(
    RRect.fromLTRBR(.252, -.040, .307, .040, const Radius.circular(.007)),
    p
      ..shader = Gradient.linear(
        const Offset(0, -.04),
        const Offset(0, .04),
        const [Color(0xFF1D2D29), Color(0xFFC2D1C5), Color(0xFF91A79A), Color(0xFF4E6558), Color(0xFF1E322B)],
        const [0, .17, .37, .77, 1],
      ),
  );
  for (var i = 0; i < 3; i++) {
    final x = .279 + i * .007;
    canvas.drawLine(
      Offset(x, -.036),
      Offset(x, .036),
      Paint()
        ..strokeWidth = .0018
        ..color = const Color(0x6C12241D),
    );
  }

  canvas.drawPath(
    housing,
    p
      ..shader = Gradient.linear(
        const Offset(.08, -.065),
        const Offset(.10, .065),
        const [Color(0xFFE0E5D4), Color(0xFF83998F), Color(0xFF2E4942), Color(0xFF182A25)],
        const [0, .29, .68, 1],
      ),
  );
  final top = Path()
    ..moveTo(.076, -.024)
    ..lineTo(.110, -.051)
    ..lineTo(.231, -.051)
    ..lineTo(.258, -.031)
    ..lineTo(.258, .025)
    ..lineTo(.231, .046)
    ..lineTo(.110, .046)
    ..lineTo(.076, .022)
    ..close();
  canvas.drawPath(
    top,
    p
      ..shader = Gradient.linear(
        const Offset(.085, -.051),
        const Offset(.249, .048),
        const [Color(0xFF658077), Color(0xFF2B4943), Color(0xFF142E2A), Color(0xFF4C6960)],
        const [0, .20, .76, 1],
      ),
  );
  canvas.drawPath(
    top,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .0015
      ..color = const Color(0x7FB7CABE),
  );

  // Engraved machining lines on the dark insert, and two polished bolts.
  for (var i = 0; i < 10; i++) {
    final x = .112 + i * .012;
    canvas.drawLine(
      Offset(x, -.045),
      Offset(x, .040),
      Paint()
        ..strokeWidth = .0008
        ..color = const Color(0x4F839B8F),
    );
  }
  for (final x in [.133, .217]) {
    final bolt = Offset(x, -.003);
    canvas.drawCircle(
      bolt,
      .015,
      p
        ..shader = null
        ..color = const Color(0xFF0C221E),
    );
    canvas.drawCircle(
      bolt,
      .0115,
      p
        ..shader = Gradient.linear(
          bolt - const Offset(.010, .010),
          bolt + const Offset(.010, .010),
          const [Color(0xFFE1E4CF), Color(0xFF688277), Color(0xFFC1CABA)],
          const [0, .54, 1],
        ),
    );
    canvas.drawLine(
      bolt + const Offset(-.006, .004),
      bolt + const Offset(.006, -.004),
      Paint()
        ..strokeWidth = .0020
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF23382D),
    );
  }

  final chuck = Path()
    ..moveTo(.056, -.013)
    ..lineTo(.081, -.027)
    ..lineTo(.090, -.019)
    ..lineTo(.090, .019)
    ..lineTo(.081, .027)
    ..lineTo(.056, .013)
    ..close();
  canvas.drawPath(
    chuck,
    p..shader = Gradient.linear(const Offset(.06, -.024), const Offset(.06, .024), const [Color(0xFFE1D4A1), Color(0xFF9D986F), Color(0xFF534F38)], const [0, .4, 1]),
  );

  // The narrow cantilever ends at the actual contact point, with a
  // tiny polished diamond at its end.
  canvas.drawLine(
    const Offset(.061, .001),
    const Offset(.003, 0),
    Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .0090
      ..color = const Color(0xFF364239),
  );
  canvas.drawLine(
    const Offset(.060, -.002),
    const Offset(.006, -.001),
    Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .0035
      ..color = const Color(0xFFE4DCB2),
  );
  canvas.drawPath(
    Path()
      ..moveTo(-.006, 0)
      ..lineTo(.006, -.005)
      ..lineTo(.013, 0)
      ..lineTo(.006, .006)
      ..close(),
    p
      ..shader = null
      ..color = const Color(0xFFF2E4BB),
  );
}
