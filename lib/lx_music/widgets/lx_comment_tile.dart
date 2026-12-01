import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:eclogae/controller/navigator_controller.dart';
import 'package:eclogae/core/extensions.dart';
import 'package:eclogae/core/icon_fonts/broken_icons.dart';
import 'package:eclogae/core/ntheme.dart';
import 'package:eclogae/ui/widgets/custom_widgets.dart';
import 'package:eclogae/ui/widgets/zoomable_image.dart';

import '../lx_models.dart';

String formatLxCommentCount(int count) {
  if (count < 10000) return count.toString();
  final useYi = count >= 100000000;
  final value = (count / (useYi ? 100000000 : 10000)).toStringAsFixed(1);
  return '${value.endsWith('.0') ? value.substring(0, value.length - 2) : value}${useYi ? '亿' : '万'}';
}

class LxCommentTile extends StatelessWidget {
  const LxCommentTile({super.key, required this.comment});

  final LxComment comment;

  @override
  Widget build(BuildContext context) => NContainer(
    margin: const EdgeInsets.only(bottom: 6),
    padding: const EdgeInsets.all(12),
    decoration: (colors) => BoxDecoration(color: colors.cardTheme, borderRadius: BorderRadius.circular(14.0.multipliedRadius)),
    child: _CommentContent(comment: comment),
  );
}

class _CommentContent extends StatelessWidget {
  const _CommentContent({required this.comment, this.isReply = false});

  final LxComment comment;
  final bool isReply;

  @override
  Widget build(BuildContext context) {
    const muted = NColors(.onSurface, opacity: 0.68);
    final metadata = [comment.timeStr, comment.location].where((part) => part.isNotEmpty).join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (!isReply) ...[_avatar(context), const SizedBox(width: 9)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NamidaText(comment.userName, style: const NText(.small, weight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (metadata.isNotEmpty) NamidaText(metadata, style: const NText(.small, size: .s11), color: muted, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            if (comment.likedCount case final likes?) ...[
              const SizedBox(width: 8),
              const NIcon(Broken.like_1, size: 15, color: muted, semanticLabel: '点赞'),
              const SizedBox(width: 4),
              NamidaText(formatLxCommentCount(likes), style: NText.small, color: muted),
            ],
          ],
        ),
        if (comment.text.isNotEmpty)
          NamidaInkWell(
            padding: const EdgeInsets.symmetric(vertical: 5),
            onLongPress: () async {
              await Clipboard.setData(ClipboardData(text: comment.text));
              snackyy(icon: Broken.copy_success, message: '已复制评论');
            },
            child: NamidaText(comment.text, style: isReply ? NText.small : NText.medium),
          ),
        if (comment.images.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (var i = 0; i < comment.images.length; i++) _thumbnail(context, i)],
            ),
          ),
        if (comment.replies.isNotEmpty)
          NContainer(
            margin: const EdgeInsetsDirectional.only(start: 8, top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: (colors) => BoxDecoration(
              color: colors.primary.withOpacityExt(0.06),
              border: BorderDirectional(start: BorderSide(color: colors.primary.withOpacityExt(0.32), width: 2)),
            ),
            child: Column(
              spacing: 6,
              children: [for (final reply in comment.replies) _CommentContent(comment: reply, isReply: true)],
            ),
          ),
      ],
    );
  }

  Widget _avatar(BuildContext context) {
    const fallback = NIcon(Broken.user, size: 18, color: NColors.onSecondaryContainer);
    final url = comment.avatar;
    final pixels = (34 * MediaQuery.devicePixelRatioOf(context)).ceil();
    return NContainer(
      width: 34,
      height: 34,
      clipBehavior: Clip.antiAlias,
      decoration: (colors) => BoxDecoration(color: colors.secondaryContainer, shape: BoxShape.circle),
      child: url == null || url.isEmpty
          ? fallback
          : Image.network(url, fit: BoxFit.cover, cacheWidth: pixels, cacheHeight: pixels, excludeFromSemantics: true, errorBuilder: (_, _, _) => fallback),
    );
  }

  Widget _thumbnail(BuildContext context, int index) {
    final radius = BorderRadius.circular(8.0.multipliedRadius);
    final pixels = (84 * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Semantics(
      button: true,
      label: '查看图片 ${index + 1}/${comment.images.length}',
      child: NamidaInkWell(
        onTap: () => NamidaNavigator.inst.navigateToRoot<void>(_ImagePreview(images: comment.images, initialIndex: index)),
        child: NContainer(
          width: 84,
          height: 84,
          clipBehavior: Clip.antiAlias,
          decoration: (colors) => BoxDecoration(color: colors.secondaryContainer, borderRadius: radius),
          foregroundDecoration: (colors) => BoxDecoration(borderRadius: radius, border: Border.all(color: colors.onSurface.withOpacityExt(0.10))),
          child: Image.network(
            comment.images[index],
            fit: BoxFit.cover,
            cacheWidth: pixels,
            cacheHeight: pixels,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const NIcon(Broken.gallery, color: NColors.onSecondaryContainer),
          ),
        ),
      ),
    );
  }
}

class _ImagePreview extends StatefulWidget {
  const _ImagePreview({required this.images, required this.initialIndex});

  final List<String> images;
  final int initialIndex;

  @override
  State<_ImagePreview> createState() => _ImagePreviewState();
}

class _ImagePreviewState extends State<_ImagePreview> {
  late int _index = widget.initialIndex;
  late final _pages = PageController(initialPage: _index);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _close() => NamidaNavigator.inst.popRoot();

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.black,
    child: Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          controller: _pages,
          itemCount: widget.images.length,
          onPageChanged: (index) => setState(() => _index = index),
          itemBuilder: (context, index) => ZoomableImage(
            imageProvider: NetworkImage(widget.images[index]),
            pagingAxis: Axis.horizontal,
            onTap: _close,
            placeholder: const Center(child: Icon(Broken.gallery, color: Colors.white70)),
          ),
        ),
        PositionedDirectional(
          top: 0,
          end: 6,
          child: SafeArea(
            child: Material(
              color: Colors.black54,
              borderRadius: BorderRadius.circular(24),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.images.length > 1)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 14),
                      child: Text('${_index + 1}/${widget.images.length}', style: const TextStyle(color: Colors.white)),
                    ),
                  IconButton(tooltip: '关闭', onPressed: _close, icon: const Icon(Broken.close_circle, color: Colors.white)),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
