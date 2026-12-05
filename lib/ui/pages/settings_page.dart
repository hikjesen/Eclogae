import 'package:flutter/material.dart';

import 'package:eclogae/base/setting_subpage_provider.dart';
import 'package:eclogae/class/route.dart';
import 'package:eclogae/controller/current_color.dart';
import 'package:eclogae/controller/player_controller.dart';
import 'package:eclogae/controller/settings_controller.dart';
import 'package:eclogae/core/constants.dart';
import 'package:eclogae/core/dimensions.dart';
import 'package:eclogae/core/enums.dart';
import 'package:eclogae/core/extensions.dart';
import 'package:eclogae/core/functions.dart';
import 'package:eclogae/core/icon_fonts/broken_icons.dart';
import 'package:eclogae/core/ntheme.dart';
import 'package:eclogae/core/translations/language.dart';
import 'package:eclogae/core/utils.dart';
import 'package:eclogae/lx_music/lx_settings_page.dart';
import 'package:eclogae/main_page_wrapper.dart';
import 'package:eclogae/ui/pages/sync_manager_page.dart';
import 'package:eclogae/ui/widgets/circular_percentages.dart';
import 'package:eclogae/ui/widgets/custom_widgets.dart';
import 'package:eclogae/ui/widgets/mascots/mascots.dart';
import 'package:eclogae/ui/widgets/settings/advanced_settings.dart';
import 'package:eclogae/ui/widgets/settings/backup_restore_settings.dart';
import 'package:eclogae/ui/widgets/settings/customization_settings.dart';
import 'package:eclogae/ui/widgets/settings/extra_settings.dart';
import 'package:eclogae/ui/widgets/settings/indexer_settings.dart';
import 'package:eclogae/ui/widgets/settings/playback_settings.dart';
import 'package:eclogae/ui/widgets/settings/theme_settings.dart';
import 'package:eclogae/ui/widgets/settings/youtube_settings.dart';

class SettingsPage extends StatelessWidget with NamidaRouteWidget {
  @override
  RouteType get route => RouteType.SETTINGS_page;

  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return BackgroundWrapper(
      child: Stack(
        children: [
          const _SettingsBackgroundGradient(),
          const Positioned.fill(
            child: NamidaMascotBackground.settings(),
          ),
          ObxO(
            rx: settings.useSettingCollapsedTiles,
            builder: (context, collapsed) => collapsed
                ? const CollapsedSettingTiles()
                : SuperSmoothListView(
                    padding: EdgeInsets.symmetric(horizontal: Dimensions.inst.getSettingsHorizontalMargin(context)),
                    children: const [
                      _QuickSuggestionsForSettings(),
                      ThemeSetting(),
                      IndexerSettings(),
                      PlaybackSettings(),
                      CustomizationSettings(),
                      YoutubeSettings(),
                      ExtrasSettings(),
                      BackupAndRestore(),
                      AdvancedSettings(),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12.0),
                        child: CustomCollapsedListTile(
                          title: _lxSettingsTitle,
                          subtitle: LxSettingsPage.subtitle,
                          icon: Broken.music_square_search,
                          page: null,
                          rawPage: _lxSettingsPage,
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12.0),
                        child: AboutPageTileWidget(),
                      ),
                      kBottomPaddingWidget,
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class SettingsSubPage extends StatelessWidget with NamidaRouteWidget {
  @override
  String? get name => title();
  @override
  RouteType get route => RouteType.SETTINGS_subpage;

  @override
  AppDocsLinks? get routeData {
    final child = this.child;
    return docsLink ?? (child is SettingSubpageProvider ? child.docsLink : null);
  }

  final String Function() title;
  final Widget child;
  final AppDocsLinks? docsLink;
  const SettingsSubPage({super.key, required this.child, required this.title, this.docsLink});
  @override
  Widget build(BuildContext context) {
    final double horizontalMargin = Dimensions.inst.getSettingsHorizontalMargin(context);
    return BackgroundWrapper(
      child: Stack(
        children: [
          const _SettingsBackgroundGradient(),
          const Positioned.fill(
            child: NamidaMascotBackground.settings(),
          ),
          SmoothSingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: horizontalMargin),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                child,
                kBottomPaddingWidget,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CollapsedSettingTiles extends StatelessWidget {
  const CollapsedSettingTiles({super.key});

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final double horizontalMargin = 0.5 * Dimensions.inst.getSettingsHorizontalMargin(context);
    return SuperSmoothListView(
      padding: EdgeInsets.symmetric(horizontal: 8.0 + horizontalMargin),
      children: [
        const _QuickSuggestionsForSettings(),
        CustomCollapsedListTile(
          title: () => lang.themeSettings,
          subtitle: lang.themeSettingsSubtitle,
          icon: Broken.brush_2,
          page: () => const ThemeSetting(),
        ),
        CustomCollapsedListTile(
          title: () => lang.indexer,
          subtitle: lang.indexerSubtitle,
          icon: Broken.component,
          page: () => const IndexerSettings(),
          trailing: const IndexingPercentage(size: 32.0),
        ),
        CustomCollapsedListTile(
          title: () => lang.playbackSetting,
          subtitle: lang.playbackSettingSubtitle,
          icon: Broken.play_cricle,
          page: () => const PlaybackSettings(),
          trailing: const VideosExtractingPercentage(size: 32.0),
        ),
        CustomCollapsedListTile(
          title: () => lang.customizations,
          subtitle: lang.customizationsSubtitle,
          icon: Broken.brush_1,
          page: () => const CustomizationSettings(),
        ),
        CustomCollapsedListTile(
          title: () => lang.youtube,
          subtitle: lang.youtubeSettingsSubtitle,
          icon: Broken.video,
          page: () => const YoutubeSettings(),
        ),
        CustomCollapsedListTile(
          title: () => lang.extras,
          subtitle: lang.extrasSubtitle,
          leading: DiscordSharingDotWrapper(
            child: NIcon(
              Broken.command_square,
              size: 24.0,
              color: NColors.defaultIcon(),
            ),
          ),
          page: () => const ExtrasSettings(),
        ),
        CustomCollapsedListTile(
          title: () => lang.backupAndRestore,
          subtitle: lang.backupAndRestoreSubtitle,
          leading: SyncStatusIconWrapper(
            icon: Broken.refresh_circle,
            iconSize: 24.0,
            color: NColors.defaultIcon(),
            showDisconnectedDot: false,
          ),
          page: () => const BackupAndRestore(),
          trailing: const ParsingJsonPercentage(size: 32.0),
        ),
        CustomCollapsedListTile(
          title: () => lang.advancedSettings,
          subtitle: lang.advancedSettingsSubtitle,
          icon: Broken.hierarchy_3,
          page: () => const AdvancedSettings(),
        ),
        const CustomCollapsedListTile(
          title: _lxSettingsTitle,
          subtitle: LxSettingsPage.subtitle,
          icon: Broken.music_square_search,
          page: null,
          rawPage: _lxSettingsPage,
        ),
        const AboutPageTileWidget(),
        // const CollapsedSettingTileWidget(),
        kBottomPaddingWidget,
      ],
    );
  }
}

String _lxSettingsTitle() => LxSettingsPage.title;
LxSettingsPage _lxSettingsPage() => const LxSettingsPage();

class CustomCollapsedListTile extends StatelessWidget {
  final Color? bgColor;
  final String Function() title;
  final String? subtitle;
  final Widget Function()? page;
  final NamidaRouteWidget Function()? rawPage;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;

  const CustomCollapsedListTile({
    super.key,
    this.bgColor,
    required this.title,
    required this.subtitle,
    required this.page,
    this.rawPage,
    this.icon,
    this.leading,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return CustomListTile(
      bgColor: bgColor,
      largeTitle: true,
      title: title(),
      subtitle: subtitle,
      icon: icon,
      leading: leading,
      dense: false,
      trailingRaw: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 8.0),
          if (trailing != null) ...[trailing!, const SizedBox(width: 8.0)],
          const Icon(
            Broken.arrow_right_3,
          ),
        ],
      ),
      onTap: () {
        final r = rawPage != null
            ? rawPage!()
            : page != null
            ? SettingsSubPage(
                title: title,
                child: page!(),
              )
            : null;
        r?.navigate();
      },
    );
  }
}

class _QuickSuggestionsForSettings extends StatelessWidget {
  const _QuickSuggestionsForSettings();

  @override
  Widget build(BuildContext context) {
    const indexer = IndexerSettings();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 12.0),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520.0),
          child: Row(
            children: [
              Expanded(
                child: _QuickSuggestionsTile(
                  icon: Broken.folder_add,
                  tooltip: lang.addFolder,
                  onTap: indexer.promptAddFolderType,
                ),
              ),
              const SizedBox(width: 8.0),
              Expanded(
                child: _QuickSuggestionsTile(
                  leading: (color) => RefreshLibraryIcon(
                    widgetKey: 'quick_suggestions',
                    size: _QuickSuggestionsTile.kIconSize,
                    color: NColors.fixed(color),
                  ),
                  tooltip: lang.refreshLibrary,
                  onTap: () => showRefreshPromptDialog(false, allowBypassing: true),
                ),
              ),
              const SizedBox(width: 8.0),
              Expanded(
                child: _QuickSuggestionsTile(
                  leading: (color) => SyncStatusIconWrapper(
                    iconSize: _QuickSuggestionsTile.kIconSize,
                    color: NColors.fixed(color),
                  ),
                  tooltip: lang.sync,
                  onTap: () => const NamidaSyncManagerPage().navigate(),
                ),
              ),
              const SizedBox(width: 8.0),
              const Expanded(child: _SleepTimerQuickTile()),
              const SizedBox(width: 8.0),
              Expanded(
                child: _QuickSuggestionsTile(
                  leading: (color) => SoundControlButtonRaw(
                    iconColor: color,
                    iconSize: _QuickSuggestionsTile.kIconSize,
                  ),
                  tooltip: lang.soundControl,
                  onTap: NamidaOnTaps.inst.openSoundControl,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SleepTimerQuickTile extends StatelessWidget {
  const _SleepTimerQuickTile();

  @override
  Widget build(BuildContext context) {
    return ObxO(
      rx: Player.inst.sleepTimerConfig,
      builder: (context, config) {
        final String detail;
        if (config.enableSleepAfterMins) {
          detail = '${config.sleepAfterMin} ${lang.minutes}';
        } else if (config.enableSleepAfterItems) {
          detail = config.sleepAfterItems.displayTrackKeyword;
        } else {
          detail = '';
        }
        final isActive = detail.isNotEmpty;
        final tooltip = isActive ? '${lang.sleepTimer} · $detail' : lang.sleepTimer;
        return _QuickSuggestionsTile(
          icon: Broken.timer_1,
          tooltip: tooltip,
          highlighted: isActive,
          showDot: isActive,
          onTap: () => NamidaDrawer.openSleepTimerDialog(context),
        );
      },
    );
  }
}

class _QuickSuggestionsTile extends StatelessWidget {
  final IconData? icon;
  final Widget Function(Color color)? leading;
  final String tooltip;
  final VoidCallback? onTap;
  final bool highlighted;
  final bool showDot;

  const _QuickSuggestionsTile({
    this.icon,
    this.leading,
    required this.tooltip,
    required this.onTap,
    this.highlighted = false,
    this.showDot = false,
  });

  static const kIconSize = 22.0;

  @override
  Widget build(BuildContext context) {
    final colors = NColorsData.of(context);
    final isDarkMode = context.isDarkMode;
    final colorScheme = CurrentColor.inst.color;
    final scaffoldBgColor = Color.alphaBlend(colors.scaffold.withOpacityExt(0.5), isDarkMode ? Colors.black : Colors.white);
    const foregroundColorOpacity = 0.8;
    final foregroundColor = Color.alphaBlend(colorScheme.withOpacityExt(0.1), colors.onSurface).withOpacityExt(foregroundColorOpacity);
    final iconColor = highlighted ? colors.primary : foregroundColor.withOpacityExt(foregroundColorOpacity * 0.9);
    final iconWidget = leading?.call(iconColor) ?? Icon(icon, size: kIconSize, color: iconColor);
    final iconContent = showDot
        ? Stack(
            clipBehavior: Clip.none,
            children: [
              iconWidget,
              Positioned(
                top: -1.0,
                right: -1.0,
                child: Container(
                  width: 7.0,
                  height: 7.0,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.primary,
                    border: Border.all(color: colors.scaffold, width: 1.0),
                  ),
                ),
              ),
            ],
          )
        : iconWidget;
    return Tooltip(
      message: tooltip,
      child: NamidaInkWell(
        onTap: onTap,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12.0.multipliedRadius),
          border: Border.all(
            color: colorScheme.withOpacityExt(0.2),
          ),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(scaffoldBgColor.withOpacityExt(0.95), colorScheme).withOpacityExt(1.0),
              Color.alphaBlend(scaffoldBgColor.withOpacityExt(0.80), colorScheme).withOpacityExt(1.0),
            ],
          ),
          boxShadow: [
            BoxShadow(
              color: colorScheme.withOpacityExt(isDarkMode ? 0.08 : 0.24),
              spreadRadius: 0.1,
              blurRadius: 4.0,
              offset: const Offset(0.0, 2.0),
            ),
          ],
        ),
        child: SizedBox(
          height: 48.0,
          child: Center(child: iconContent),
        ),
      ),
    );
  }
}

class _SettingsBackgroundGradient extends StatelessWidget {
  const _SettingsBackgroundGradient();

  @override
  Widget build(BuildContext context) {
    final isDarkMode = context.isDarkMode;
    final firstC = context.theme.appBarTheme.backgroundColor ?? CurrentColor.inst.color.withOpacityExt(isDarkMode ? 0.0 : 0.1);
    final secondC = CurrentColor.inst.color.withOpacityExt(isDarkMode ? 0.16 : 0.24);
    return Container(
      height: context.height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.2, 1.0],
          colors: [
            firstC,
            secondC,
          ],
        ),
      ),
    );
  }
}
