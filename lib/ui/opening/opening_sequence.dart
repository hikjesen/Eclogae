import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'needlefall.dart';
import 'opening_style.dart';
import 'paper_score.dart';
import 'resonance_bloom.dart';

const _durations = {
  OpeningStyle.needlefall: Duration(milliseconds: 1800),
  OpeningStyle.paperScore: Duration(milliseconds: 1950),
  OpeningStyle.resonanceBloom: Duration(milliseconds: 2150),
};

class OpeningSequence extends StatefulWidget {
  final OpeningStyle style;
  final VoidCallback onFinished;
  final bool preview;
  final bool reduceMotion;
  final String? dismissLabel;
  final String? replayLabel;

  const OpeningSequence({super.key, required this.style, required this.onFinished, this.preview = false, this.reduceMotion = false, this.dismissLabel, this.replayLabel})
    : assert(style != OpeningStyle.off);

  @override
  State<OpeningSequence> createState() => _OpeningSequenceState();
}

class _OpeningSequenceState extends State<OpeningSequence> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this)..addStatusListener(_onStatus);
  bool? _still;
  bool _finished = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(OpeningSequence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.style != oldWidget.style) {
      _still = null;
      _finished = false;
    }
    _syncMotion();
  }

  void _syncMotion() {
    final still = widget.reduceMotion || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (_still == still || _finished) return;
    _still = still;
    _clock.duration = _durations[widget.style]!;
    if (still) {
      _clock.value = 1;
      if (!widget.preview) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _still == true) _finish();
        });
      }
    } else {
      _clock.forward(from: 0);
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && !widget.preview && _still == false) _finish();
  }

  void _finish() {
    if (_finished) return;
    _finished = true;
    if (!_clock.isCompleted) _clock.value = 1;
    widget.onFinished();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ink = widget.style == OpeningStyle.paperScore ? const Color(0xff302a25) : const Color(0xfff1eee6);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _finish},
        child: Focus(
          autofocus: widget.preview,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Semantics(
                label: 'Eclogae',
                hint: widget.dismissLabel,
                button: true,
                onTap: _finish,
                child: ExcludeSemantics(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _finish,
                    child: OpeningArtwork(style: widget.style, progress: _clock),
                  ),
                ),
              ),
              if (widget.preview)
                SafeArea(
                  minimum: const EdgeInsets.all(6),
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Material(
                      color: Colors.transparent,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_still == false)
                            IconButton(color: ink, tooltip: widget.replayLabel, icon: const Icon(Icons.replay_rounded), onPressed: () => _clock.forward(from: 0)),
                          IconButton(color: ink, tooltip: MaterialLocalizations.of(context).closeButtonTooltip, icon: const Icon(Icons.close_rounded), onPressed: _finish),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The same clock can be played live or held at a precise frame for a proof.
class OpeningArtwork extends StatelessWidget {
  final OpeningStyle style;
  final Animation<double> progress;

  const OpeningArtwork({super.key, required this.style, required this.progress}) : assert(style != OpeningStyle.off);

  @override
  Widget build(BuildContext context) {
    final (ground, ink, alignment, family, sizeFactor, tracking, weight, italic) = switch (style) {
      OpeningStyle.needlefall => (0xff101c1b, 0xfff4ecd6, Alignment.bottomLeft, 'serif', .194, -.044, FontWeight.w400, true),
      OpeningStyle.paperScore => (0xfff1e9d8, 0xff26261e, Alignment.topLeft, 'sans-serif', .205, -.068, FontWeight.w800, false),
      OpeningStyle.resonanceBloom => (0xff160f29, 0xffeee6fb, Alignment.bottomCenter, 'serif', .09, .105, FontWeight.w400, false),
      OpeningStyle.off => throw StateError('An inactive opening has no artwork.'),
    };
    return ColoredBox(
      color: Color(ground),
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: _OpeningPainter(style, progress), willChange: true)),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final h = constraints.maxHeight;
                final unit = math.min(w, h);
                final fontSize = math.min(unit * sizeFactor, 126.0);
                final wordmark = Text(
                  style == OpeningStyle.resonanceBloom ? 'ECLOGAE' : 'Eclogae',
                  textDirection: TextDirection.ltr,
                  maxLines: 1,
                  style: TextStyle(
                    inherit: false,
                    color: Color(ink),
                    fontFamily: family,
                    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
                    fontWeight: weight,
                    fontSize: fontSize,
                    letterSpacing: fontSize * tracking,
                    height: 1.12,
                  ),
                );
                return Padding(
                  padding: EdgeInsets.fromLTRB(w * .075, h * .105, w * .075, h * .105),
                  child: Align(
                    alignment: alignment,
                    child: AnimatedBuilder(
                      animation: progress,
                      child: FittedBox(fit: BoxFit.scaleDown, child: wordmark),
                      builder: (context, child) {
                        final reveal = Curves.easeOut.transform((progress.value / .64).clamp(0.0, 1.0));
                        return Transform.translate(offset: Offset(0, 7 * (1 - reveal)), child: child);
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _OpeningPainter extends CustomPainter {
  final OpeningStyle style;
  final Animation<double> progress;

  _OpeningPainter(this.style, this.progress) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    switch (style) {
      case OpeningStyle.needlefall:
        paintNeedlefall(canvas, size, progress.value);
      case OpeningStyle.paperScore:
        paintPaperScore(canvas, size, progress.value);
      case OpeningStyle.resonanceBloom:
        paintResonanceBloom(canvas, size, progress.value);
      case OpeningStyle.off:
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OpeningPainter other) => other.style != style || other.progress != progress;
}
