import 'dart:async';

import 'package:flutter/material.dart';

import 'chan_api.dart';
import 'chan_session.dart';
import 'models.dart';
import 'saved_thread.dart';
import 'viewer_page.dart';
import 'widgets.dart';

void openThread(BuildContext context, ChanSession session, ChanThread thread) {
  FocusScope.of(context).unfocus();
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => ThreadPage(session: session, thread: thread),
  ));
}

/// Grid of the thread's pictures and videos.
class ThreadPage extends StatefulWidget {
  const ThreadPage({super.key, required this.session, required this.thread});

  final ChanSession session;
  final ChanThread thread;

  @override
  State<ThreadPage> createState() => _ThreadPageState();
}

class _ThreadPageState extends State<ThreadPage> {
  /// What 4chan returned. Null for a saved thread, shown from the phone.
  ThreadContent? _content;
  Object? _error;

  ChanSession get _session => widget.session;
  String get _key => widget.thread.key;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      await _session.init();
      if (_session.savedThread(_key) != null) {
        await _session.refreshSaved(_key);
      } else {
        final content = await _session.api
            .thread(widget.thread.board, widget.thread.no);
        if (mounted) setState(() => _content = content);
      }
    } catch (e) {
      if (!mounted) return;
      if (_session.savedThread(_key) == null && _content == null) {
        setState(() => _error = e);
      } else {
        _snack(e is ChanNotFound
            ? 'This thread is now gone from 4chan.'
            : 'Could not check for new images.');
      }
    }
  }

  void _snack(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        action: action,
        persist: false,
      ));
  }

  Future<void> _toggleSaved(SavedThread? saved) async {
    if (saved == null) {
      final content = _content;
      if (content == null) return;
      unawaited(_session.save(content));
      return;
    }
    final gone = saved.status == SavedStatus.gone;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete saved thread?'),
        content: Text(
          'This frees ${formatBytes(saved.bytes)}. '
          '${gone ? 'The thread is gone from 4chan, so you cannot get it back. ' : ''}'
          'Images you downloaded to your gallery stay there.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    // Keep showing a thread that is still on 4chan.
    _content ??= gone
        ? null
        : ThreadContent(
            info: saved.info,
            media: saved.media,
            archived: saved.status == SavedStatus.archived,
          );
    await _session.deleteSaved(_key);
    if (gone && mounted) Navigator.of(context).pop();
  }

  Future<void> _downloadAll(List<ChanMedia> media) async {
    final fresh = media.where((m) => !_session.inGallery(m)).toList();
    if (fresh.isEmpty) {
      _snack(
        'You already downloaded all of these.',
        action: SnackBarAction(
          label: 'Download again',
          onPressed: () => _session.downloadAll(_key, media),
        ),
      );
      return;
    }
    final skipped = media.length - fresh.length;
    final size = fresh.fold(0, (sum, m) => sum + m.size);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Download ${countLabel(fresh.length)}?'),
        content: Text(
          '${formatBytes(size)} will go to the "This App Exists" album in '
          'your gallery.'
          '${skipped == 0 ? '' : ' Skipping $skipped you already have.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Download'),
          ),
        ],
      ),
    );
    if (confirmed == true) unawaited(_session.downloadAll(_key, fresh));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        final saved = _session.savedThread(_key);
        final media = saved?.media ?? _content?.media;
        final job = _session.galleryJob(_key);
        return Scaffold(
          appBar: AppBar(
            title: Text(widget.thread.displayTitle),
            actions: [
              IconButton(
                tooltip: saved == null ? 'Save thread' : 'Delete saved thread',
                icon: Icon(
                    saved == null ? Icons.bookmark_border : Icons.bookmark),
                onPressed: media == null ? null : () => _toggleSaved(saved),
              ),
              IconButton(
                tooltip: 'Download all',
                icon: const Icon(Icons.download),
                onPressed: media == null ||
                        media.isEmpty ||
                        (job != null && !job.finished)
                    ? null
                    : () => _downloadAll(media),
              ),
            ],
          ),
          body: media == null
              ? _error == null
                  ? const Center(child: CircularProgressIndicator())
                  : ChanMessage(
                      icon: Icons.cloud_off,
                      text: loadErrorText(_error!,
                          notFound: 'This thread is gone from 4chan.'),
                      onRetry: _load,
                    )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(child: _summary(media, saved)),
                      if (saved != null)
                        SliverToBoxAdapter(child: _saveStatus(saved)),
                      if (job != null)
                        SliverToBoxAdapter(child: _jobStatus(job)),
                      if (media.isEmpty)
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: ChanMessage(
                            icon: Icons.image_not_supported_outlined,
                            text: 'This thread has no images.',
                          ),
                        )
                      else
                        _grid(context, media),
                    ],
                  ),
                ),
        );
      },
    );
  }

  Widget _summary(List<ChanMedia> media, SavedThread? saved) {
    final size = media.fold(0, (sum, m) => sum + m.size);
    final status = switch (saved?.status) {
      SavedStatus.gone => ' · gone from 4chan',
      SavedStatus.archived => ' · archived',
      _ => _content?.archived == true ? ' · archived' : '',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Text(
          '${countLabel(media.length)} · ${formatBytes(size)}$status'),
    );
  }

  Widget _saveStatus(SavedThread saved) {
    final count = '${saved.savedCount} of ${saved.wantedCount}';
    if (saved.downloading) {
      return _StatusBar(
        text: 'Saving on your phone: $count',
        progress: saved.wantedCount == 0
            ? null
            : saved.savedCount / saved.wantedCount,
      );
    }
    if (saved.error != null || saved.failed > 0 || !saved.complete) {
      return _StatusBar(
        text: saved.error ?? 'Saved $count. The rest could not be loaded.',
        action: 'Retry',
        onAction: () => _session.retrySave(_key),
      );
    }
    return _StatusBar(
      icon: Icons.bookmark,
      text: 'Saved on your phone · ${formatBytes(saved.bytes)}'
          '${saved.missing.isEmpty ? '' : ' · ${saved.missing.length} already deleted by 4chan'}',
    );
  }

  Widget _jobStatus(GalleryJob job) {
    if (!job.finished) {
      return _StatusBar(
        text: 'Downloading: ${job.done} of ${job.total}',
        progress: (job.done + job.failed) / job.total,
        action: 'Cancel',
        onAction: () => _session.clearGalleryJob(_key),
      );
    }
    final failed = job.failed == 0 ? '' : ' · ${job.failed} failed';
    return _StatusBar(
      icon: job.error == null && job.failed == 0
          ? Icons.check_circle_outline
          : Icons.error_outline,
      text: job.error ?? 'Downloaded ${countLabel(job.done)}$failed',
      action: 'OK',
      onAction: () => _session.clearGalleryJob(_key),
    );
  }

  Widget _grid(BuildContext context, List<ChanMedia> media) => SliverPadding(
        padding: EdgeInsets.fromLTRB(
            4, 4, 4, 4 + MediaQuery.paddingOf(context).bottom),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 150,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
          ),
          itemCount: media.length,
          itemBuilder: (context, i) => _MediaTile(
            key: ValueKey(media[i].tim),
            session: _session,
            media: media[i],
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) =>
                  ViewerPage(session: _session, media: media, initialIndex: i),
            )),
          ),
        ),
      );
}

class _MediaTile extends StatelessWidget {
  const _MediaTile({
    super.key,
    required this.session,
    required this.media,
    required this.onTap,
  });

  final ChanSession session;
  final ChanMedia media;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: media.isVideo ? 'Video' : 'Image',
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ChanThumbnail(session: session, media: media),
              if (media.isVideo || media.isGif)
                Positioned(
                  right: 4,
                  bottom: 4,
                  child: media.isVideo
                      ? const ChanBadge(icon: Icons.play_arrow)
                      : const ChanBadge(text: 'GIF'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.text,
    this.icon,
    this.progress,
    this.action,
    this.onAction,
  });

  final String text;
  final IconData? icon;
  final double? progress;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      color: colors.secondaryContainer,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, color: colors.onSecondaryContainer),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text,
                        style: TextStyle(color: colors.onSecondaryContainer)),
                    if (progress != null) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(value: progress),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (action != null)
                TextButton(onPressed: onAction, child: Text(action!)),
            ],
          ),
        ),
      ),
    );
  }
}
