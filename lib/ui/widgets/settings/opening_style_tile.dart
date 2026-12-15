import 'package:flutter/material.dart';

import 'package:eclogae/controller/navigator_controller.dart';
import 'package:eclogae/controller/settings_controller.dart';
import 'package:eclogae/core/icon_fonts/broken_icons.dart';
import 'package:eclogae/core/ntheme.dart';
import 'package:eclogae/core/translations/language.dart';
import 'package:eclogae/core/utils.dart';
import 'package:eclogae/ui/opening/opening_sequence.dart';
import 'package:eclogae/ui/opening/opening_style.dart';
import 'package:eclogae/ui/widgets/custom_widgets.dart';

class OpeningStyleTile extends StatelessWidget {
  final Color? bgColor;

  const OpeningStyleTile({super.key, this.bgColor});

  static String styleText(OpeningStyle style) => switch (style) {
    OpeningStyle.needlefall => lang.openingNeedlefall,
    OpeningStyle.paperScore => lang.openingPaperScore,
    OpeningStyle.resonanceBloom => lang.openingResonanceBloom,
    OpeningStyle.off => lang.openingOff,
  };

  void _preview(BuildContext context, OpeningStyle style) {
    final navigator = NamidaNavigator.inst;
    navigator.enterFullScreen(
      OpeningSequence(
        style: style,
        preview: true,
        reduceMotion: settings.extra.reduceAnimations.value || MediaQuery.disableAnimationsOf(context),
        dismissLabel: lang.openingDismiss,
        replayLabel: lang.restart,
        onFinished: navigator.exitFullScreen,
      ),
      setOrientations: false,
    );
  }

  void _openOptions() {
    final setting = settings.extra.openingStyle;
    NamidaNavigator.inst.navigateDialog(
      dialog: CustomBlurryDialog(
        title: lang.openingScene,
        icon: Broken.play_circle,
        normalTitleStyle: true,
        horizontalInset: 24.0,
        actions: const [DoneButton()],
        child: ObxO(
          rx: setting,
          builder: (context, selected) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final style in OpeningStyle.values)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: ListTileWithCheckMark(active: selected == style, icon: null, title: styleText(style), onTap: () => setting.save(style)),
                      ),
                      if (style != OpeningStyle.off) ...[
                        const SizedBox(width: 4.0),
                        Tooltip(
                          message: '${lang.preview}: ${styleText(style)}',
                          child: NamidaTextButton(text: lang.preview, onTap: () => _preview(context, style)),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CustomListTile(
      bgColor: bgColor,
      icon: Broken.play_circle,
      title: lang.openingScene,
      onTap: _openOptions,
      trailing: ObxO(
        rx: settings.extra.openingStyle,
        builder: (context, style) => NamidaText(styleText(style), style: NText.medium, textAlign: TextAlign.end),
      ),
    );
  }
}
