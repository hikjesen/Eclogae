import 'dart:math' as math;
import 'dart:ui';

const _ink = Color(0xff160f29);
const _voices = <Color>[Color(0xffb892ff), Color(0xffff94cc), Color(0xff9ddfff)];
const _turn = 2 * math.pi;
const _samples = 336;
const _section = 7;

double _ease(double x) {
  final u = x.clamp(0.0, 1.0);
  return u * u * (3 - 2 * u);
}

double _mix(double a, double b, double x) => a + (b - a) * x;

class _TracePoint {
  final Offset xy;
  final double z;

  const _TracePoint(this.xy, this.z);
}

// A 3:7 toroidal harmonic projects the voices into a single woven rosette.
// Each voice has its own phase and azimuth until they synchronize.
_TracePoint _sample(int voice, double u, double t, double wind, double lock) {
  final band = voice - 1.0;
  final p = _turn * u;
  final phase = 7 * p + _mix(0.84, 0.15, lock) * band + 0.6 * (1 - wind);
  final azimuth = 3 * p + _mix(0.27, -0.065, lock) * band + 0.54 - 0.27 * wind;
  final radius = 0.61 + 0.34 * math.cos(phase);
  final z = 0.28 * math.sin(phase);
  final pitch = _mix(0.56, 0.35, lock);
  final x = radius * math.cos(azimuth);
  final y = radius * math.sin(azimuth) * math.cos(pitch) - z * math.sin(pitch);
  final depth = radius * math.sin(azimuth) * math.sin(pitch) + z * math.cos(pitch);
  const bank = -0.27;
  final bx = x * math.cos(bank) - y * math.sin(bank);
  final by = x * math.sin(bank) + y * math.cos(bank);

  // Three spatially separated audio traces curl into the harmonic in turn.
  final s = u * 2 - 1;
  final wave = 4.5 * p + voice * 0.93 + 0.7 * t;
  final envelope = 0.48 + 0.52 * (1 - s * s);
  final lineY = 0.29 * band + 0.085 * math.sin(wave) * envelope + 0.022 * math.sin(2 * wave - 0.5) + 0.11 * s;
  return _TracePoint(Offset(_mix(0.92 * s, bx, wind), _mix(lineY, by, wind)), _mix(0.1 * math.cos(wave), depth, wind));
}

Path _trace(List<_TracePoint> points, int start, int end) {
  final first = points[start].xy;
  final path = Path()..moveTo(first.dx, first.dy);
  for (int i = start + 1; i <= end; i++) {
    final p = points[i].xy;
    path.lineTo(p.dx, p.dy);
  }
  return path;
}

void _atmosphere(Canvas canvas, Offset center, double radius, Color color) {
  canvas.drawCircle(
    center,
    radius,
    Paint()..shader = Gradient.radial(center, radius, [color, color.withValues(alpha: color.a * 0.3), color.withValues(alpha: 0)], const [0, 0.52, 1]),
  );
}

void paintResonanceBloom(Canvas canvas, Size size, double t) {
  final scale = math.min(size.width * 0.455, size.height * 0.345);
  final lock = _ease((t - 0.48) / 0.43);
  final winds = List.generate(3, (i) => _ease((t - 0.026 * i) / 0.88));
  final points = List.generate(3, (i) => List.generate(_samples + 1, (j) => _sample(i, j / _samples, t, winds[i], lock)));

  canvas.save();
  canvas.translate(size.width * 0.5, size.height * 0.43);
  canvas.scale(scale);
  _atmosphere(canvas, const Offset(-0.3, -0.25), 1.23, const Color(0x643c256d));
  _atmosphere(canvas, const Offset(0.27, 0.21), 1.12, const Color(0x4a59234e));
  _atmosphere(canvas, const Offset(0.36, -0.16), 0.93, const Color(0x34233e73));

  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  // Short, decaying echoes occupy the periphery rather than surrounding the
  // entire figure with a blur. Their length and position follow the waveform.
  final sections = <({int voice, int start, double z})>[];
  for (int i = 0; i < 3; i++) {
    final color = _voices[i];
    final line = points[i];
    for (int echo = 0; echo < 2; echo++) {
      final start = (17 + 52 * i + 153 * echo) % (_samples - 43);
      for (int j = 0; j < 6; j++) {
        final path = Path();
        final begin = start + j * 7;
        for (int k = begin; k <= begin + 7; k++) {
          final p = line[k].xy;
          final displacement = math.sin((k - start) * math.pi / 42);
          final q = p * (1 + 0.14 * winds[i] * displacement) + Offset(0, (1 - winds[i]) * (echo == 0 ? -0.065 : 0.065) * displacement);
          if (k == begin) {
            path.moveTo(q.dx, q.dy);
          } else {
            path.lineTo(q.dx, q.dy);
          }
        }
        canvas.drawPath(
          path,
          stroke
            ..strokeWidth = 0.003
            ..color = color.withValues(alpha: 0.2 * math.sin((j + 0.5) * math.pi / 6)),
        );
      }
    }
    final path = _trace(line, 0, _samples);
    canvas.drawPath(
      path,
      stroke
        ..strokeWidth = 0.055
        ..color = color.withValues(alpha: 0.035 + 0.022 * lock),
    );
    canvas.drawPath(
      path,
      stroke
        ..strokeWidth = 0.024
        ..color = color.withValues(alpha: 0.1 + 0.035 * lock),
    );
    for (int j = 0; j < _samples; j += _section) {
      sections.add((voice: i, start: j, z: line[j + _section ~/ 2].z));
    }
  }

  // Render the front of the weave over its back, including a narrow shadow
  // along overpasses. Vary the filament's exposure, not its geometry, locally.
  sections.sort((a, b) => a.z.compareTo(b.z));
  const pulses = [0.17, 0.37, 0.576];
  for (final section in sections) {
    final i = section.voice;
    final j = section.start;
    final u = (j + _section * 0.5) / _samples;
    final wind = winds[i];
    final color = _voices[i];
    final pulse = _mix(pulses[(i + 1) % 3], pulses[i], _ease(t));
    final distance = u - pulse;
    final flare = math.exp(-distance * distance * 460);
    final exposure = (0.67 + section.z * 0.65 + 0.12 * math.cos(_turn * 3 * u - 4 * t + i) + 0.24 * flare).clamp(0.25, 1.0);
    final tip = _mix(0.45 + 0.55 * _ease(9 * math.min(u, 1 - u)), 1, wind);
    final path = _trace(points[i], math.max(0, j - 1), math.min(_samples, j + _section + 1));
    if (section.z > 0.01) {
      canvas.drawPath(
        path,
        stroke
          ..strokeWidth = 0.019
          ..color = _ink.withValues(alpha: 0.55 * wind),
      );
    }
    canvas.drawPath(
      path,
      stroke
        ..strokeWidth = 0.006 + 0.005 * exposure
        ..color = Color.lerp(color, const Color(0xfff1eaff), 0.64 * flare)!.withValues(alpha: exposure * tip),
    );
    canvas.drawPath(
      path,
      stroke
        ..strokeWidth = 0.003
        ..color = const Color(0xfff8efff).withValues(alpha: (0.14 * exposure + 0.34 * flare) * tip),
    );
  }

  // Three traveling antinodes leave tiny phosphor blooms on the actual trace.
  for (int i = 0; i < 3; i++) {
    final u = _mix(pulses[(i + 1) % 3], pulses[i], _ease(t));
    final node = _sample(i, u, t, winds[i], lock).xy;
    _atmosphere(canvas, node, 0.045, _voices[i].withValues(alpha: 0.38));
    canvas.drawCircle(node, 0.011, Paint()..color = _voices[i]);
    canvas.drawCircle(node, 0.0055, Paint()..color = const Color(0xfff9f0ff));
  }
  canvas.restore();
}
