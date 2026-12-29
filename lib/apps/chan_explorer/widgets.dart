import 'package:flutter/material.dart';

import 'chan_api.dart';
import 'chan_session.dart';
import 'models.dart';
import 'saved_thread.dart';

/// Full-page message with an optional button (error, empty list…).
class ChanMessage extends StatelessWidget {
  const ChanMessage({
    super.key,
    required this.icon,
    required this.text,
    this.onRetry,
  });

  final IconData icon;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: 16),
            Text(text, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String loadErrorText(Object error, {required String notFound}) =>
    error is ChanNotFound
        ? notFound
        : 'Could not reach 4chan. Check your connection.';

/// Thumbnail filling its box, with a placeholder while loading or if missing.
class ChanThumbnail extends StatelessWidget {
  const ChanThumbnail({super.key, required this.session, required this.media});

  final ChanSession session;
  final ChanMedia? media;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final media = this.media;
    Widget placeholder(IconData icon) =>
        Center(child: Icon(icon, color: colors.outline));
    return ColoredBox(
      color: colors.surfaceContainerHighest,
      child: media == null
          ? placeholder(Icons.image_not_supported_outlined)
          : Image(
              image: session.thumbnail(media),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) =>
                  placeholder(Icons.broken_image_outlined),
            ),
    );
  }
}

/// Small dark label drawn over a picture.
class ChanBadge extends StatelessWidget {
  const ChanBadge({super.key, this.icon, this.text});

  final IconData? icon;
  final String? text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) Icon(icon, size: 14, color: Colors.white),
            if (icon != null && text != null) const SizedBox(width: 4),
            if (text != null)
              Flexible(
                child: Text(
                  text!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A thread in the catalog or in a list of saved threads.
class ThreadCard extends StatelessWidget {
  const ThreadCard({
    super.key,
    required this.session,
    required this.thread,
    required this.onTap,
    this.showBoard = false,
  });

  final ChanSession session;
  final ChanThread thread;
  final VoidCallback onTap;
  final bool showBoard;

  static const width = 180.0;
  static const _coverHeight = 170.0;

  /// Room for the picture and four lines of text at the user's text size.
  static double height(BuildContext context) =>
      _coverHeight + 20 + MediaQuery.textScalerOf(context).scale(76);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final saved = session.savedThread(thread.key);
    final hasTitle = thread.title.isNotEmpty;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _coverHeight,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ChanThumbnail(session: session, media: thread.cover),
                  Positioned(
                    left: 6,
                    top: 6,
                    right: 6,
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        if (showBoard) ChanBadge(text: '/${thread.board}/'),
                        if (saved != null)
                          const ChanBadge(icon: Icons.bookmark, text: 'Saved'),
                        if (saved?.status == SavedStatus.gone)
                          const ChanBadge(text: 'Gone from 4chan'),
                      ],
                    ),
                  ),
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: ChanBadge(
                      icon: Icons.photo_library_outlined,
                      text: '${saved?.media.length ?? thread.imageCount}',
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hasTitle)
                      Text(
                        thread.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.25,
                        ),
                      ),
                    Expanded(
                      child: LayoutBuilder(builder: (context, box) {
                        final style = theme.textTheme.bodySmall!.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          height: 1.3,
                        );
                        final line = MediaQuery.textScalerOf(context)
                                .scale(style.fontSize!) *
                            style.height!;
                        final lines = (box.maxHeight / line).floor();
                        if (lines < 1) return const SizedBox.shrink();
                        return Text(
                          hasTitle ? thread.excerpt : thread.displayTitle,
                          maxLines: lines,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                        );
                      }),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
