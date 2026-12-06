import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:eclogae/ui/opening/opening_sequence.dart';
import 'package:eclogae/ui/opening/opening_style.dart';

void main() {
  Widget scene(VoidCallback onFinished, {OpeningStyle style = OpeningStyle.needlefall, bool preview = false, bool reduceMotion = false, bool systemReduce = false}) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: systemReduce),
      child: OpeningSequence(style: style, onFinished: onFinished, preview: preview, reduceMotion: reduceMotion, replayLabel: 'Replay'),
    ),
  );

  double progress(WidgetTester tester) => tester.widget<OpeningArtwork>(find.byType(OpeningArtwork)).progress.value;

  for (final style in OpeningStyle.values.where((style) => style != OpeningStyle.off)) {
    testWidgets('${style.name} plays once and holds the landing frame', (tester) async {
      var finishes = 0;
      await tester.pumpWidget(scene(() => finishes++, style: style));
      await tester.pump(const Duration(milliseconds: 600));
      expect(progress(tester), inExclusiveRange(0, 1));
      await tester.pump(const Duration(seconds: 3));
      expect(progress(tester), 1);
      expect(finishes, 1);
      await tester.tapAt(const Offset(30, 40));
      expect(finishes, 1);
    });
  }

  testWidgets('tapping a cold opening settles it immediately and signals only once', (tester) async {
    var finishes = 0;
    await tester.pumpWidget(scene(() => finishes++));
    await tester.tapAt(const Offset(30, 40));
    expect(progress(tester), 1);
    await tester.pump(const Duration(seconds: 4));
    expect(finishes, 1);
  });

  testWidgets('preview holds the end, replays and closes independently', (tester) async {
    var closes = 0;
    await tester.pumpWidget(scene(() => closes++, preview: true));
    await tester.pump(const Duration(seconds: 3));
    expect(closes, 0);
    await tester.tap(find.byTooltip('Replay'));
    await tester.pump();
    expect(progress(tester), 0);
    await tester.pump(const Duration(milliseconds: 280));
    expect(progress(tester), inExclusiveRange(0, 1));
    await tester.tap(find.byTooltip('Close'));
    expect(closes, 1);
  });

  for (final system in [true, false]) {
    testWidgets('static preview and immediate handoff with ${system ? "system" : "app"} reduced motion', (tester) async {
      var finishes = 0;
      await tester.pumpWidget(scene(() => finishes++, preview: true, reduceMotion: !system, systemReduce: system));
      expect(progress(tester), 1);
      expect(find.byTooltip('Replay'), findsNothing);
      await tester.pump(const Duration(seconds: 3));
      expect(finishes, 0);
      await tester.tapAt(const Offset(30, 40));
      expect(finishes, 1);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(scene(() => finishes++, reduceMotion: !system, systemReduce: system));
      expect(progress(tester), 1);
      expect(finishes, 2);
    });
  }
}
