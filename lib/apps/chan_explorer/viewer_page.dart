import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chan_session.dart';
import 'gallery.dart';
import 'models.dart';
import 'video_view.dart';

/// Fullscreen gallery: swipe between files, pinch or double-tap to zoom,
/// tap to hide the buttons.
class ViewerPage extends StatefulWidget {
  const ViewerPage({
    super.key,
    required this.session,
    required this.media,
    required this.initialIndex,
  });

  final ChanSession session;
  final List<ChanMedia> media;
  final int initialIndex;

  @override
  State<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends State<ViewerPage> {
  late final _pages = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  bool _controls = true;
  bool _zoomed = false;

  /// Fingers on the screen. With two, swiping is off so the pinch wins.
  int _fingers = 0;

  ChanSession get _session => widget.session;
  ChanMedia get _current => widget.media[_index];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preloadNeighbours();
  }

  @override
  void dispose() {
    _pages.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _preloadNeighbours() {
    for (final i in [_index + 1, _index - 1]) {
      if (i < 0 || i >= widget.media.length) continue;
      final media = widget.media[i];
      if (media.isVideo) continue;
      precacheImage(_session.fullImage(media), context, onError: (_, __) {});
    }
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    SystemChrome.setEnabledSystemUIMode(
        _controls ? SystemUiMode.edgeToEdge : SystemUiMode.immersive);
  }

  void _countFinger(int change) {
    final before = _fingers;
    _fingers = (_fingers + change).clamp(0, 10);
    if ((before > 1) != (_fingers > 1)) setState(() {});
  }

  Future<void> _download({bool again = false}) async {
    final media = _current;
    if (!again && _session.inGallery(media)) {
      _snack(
        'You already downloaded this one.',
        action: SnackBarAction(
          label: 'Download again',
          onPressed: () => _download(again: true),
        ),
      );
      return;
    }
    String result;
    try {
      await _session.downloadToGallery(media);
      result = 'Saved to your gallery';
    } on GalleryBlocked catch (e) {
      result = e.message;
    } catch (_) {
      result = 'Download failed. Check your connection.';
    }
    if (mounted) _snack(result);
  }

  void _snack(String text, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        action: action,
        persist: false,
        duration: const Duration(seconds: 2),
      ));
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        extendBodyBehindAppBar: true,
        appBar: _controls ? _bar() : null,
        body: Listener(
          onPointerDown: (_) => _countFinger(1),
          onPointerUp: (_) => _countFinger(-1),
          onPointerCancel: (_) => _countFinger(-1),
          child: PageView.builder(
            controller: _pages,
            physics: _zoomed || _fingers > 1
                ? const NeverScrollableScrollPhysics()
                : null,
            itemCount: widget.media.length,
            onPageChanged: (i) {
              setState(() {
                _index = i;
                _zoomed = false;
              });
              _preloadNeighbours();
            },
            itemBuilder: (context, i) {
              final media = widget.media[i];
              final key = ValueKey(media.tim);
              if (media.isVideo) {
                return VideoView(
                  key: key,
                  session: _session,
                  media: media,
                  active: i == _index,
                  showControls: _controls,
                  onTap: _toggleControls,
                );
              }
              return _ZoomableImage(
                key: key,
                session: _session,
                media: media,
                active: i == _index,
                onTap: _toggleControls,
                onZoomed: (zoomed) {
                  if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
                },
              );
            },
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _bar() => AppBar(
        backgroundColor: Colors.black54,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text('${_index + 1} / ${widget.media.length}'),
        actions: [
          ListenableBuilder(
            listenable: _session,
            builder: (context, _) {
              if (_session.savingToGallery(_current)) {
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              return IconButton(
                tooltip: 'Download',
                icon: Icon(_session.inGallery(_current)
                    ? Icons.download_done
                    : Icons.download),
                onPressed: _download,
              );
            },
          ),
        ],
      );
}

class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({
    super.key,
    required this.session,
    required this.media,
    required this.active,
    required this.onTap,
    required this.onZoomed,
  });

  final ChanSession session;
  final ChanMedia media;
  final bool active;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoomed;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage>
    with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..addListener(() => _transform.value = _tween!.evaluate(_animation));
  Matrix4Tween? _tween;
  Offset _doubleTap = Offset.zero;

  // Chosen once: the picture must not reload if its thread gets saved while
  // it is on screen.
  late ImageProvider _image = widget.session.fullImage(widget.media);
  late final ImageProvider _thumb = widget.session.thumbnail(widget.media);

  bool get _isZoomed => _transform.value.getMaxScaleOnAxis() > 1.01;

  @override
  void initState() {
    super.initState();
    _transform.addListener(() {
      if (widget.active) widget.onZoomed(_isZoomed);
    });
  }

  @override
  void didUpdateWidget(_ZoomableImage old) {
    super.didUpdateWidget(old);
    // Swiped away: back to normal size for the next visit.
    if (old.active && !widget.active) _transform.value = Matrix4.identity();
  }

  @override
  void dispose() {
    _animation.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    const scale = 2.5;
    final target = _isZoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
          ..translateByDouble(
              _doubleTap.dx * (1 - scale), _doubleTap.dy * (1 - scale), 0, 1)
          ..scaleByDouble(scale, scale, 1, 1));
    _tween = Matrix4Tween(begin: _transform.value.clone(), end: target);
    _animation.forward(from: 0);
  }

  void _retry() {
    unawaited(_image.evict());
    setState(() => _image = widget.session.fullImage(widget.media));
  }

  @override
  Widget build(BuildContext context) {
    final thumb = Image(
      image: _thumb,
      fit: BoxFit.contain,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onDoubleTapDown: (details) => _doubleTap = details.localPosition,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _transform,
        maxScale: 8,
        child: SizedBox.expand(
          child: Image(
            key: ObjectKey(_image),
            image: _image,
            fit: BoxFit.contain,
            // The thumbnail stands in until the full image is there.
            frameBuilder: (_, child, frame, __) => frame != null
                ? child
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      thumb,
                      const Center(child: CircularProgressIndicator()),
                    ],
                  ),
            errorBuilder: (_, __, ___) => Stack(
              fit: StackFit.expand,
              children: [
                thumb,
                Center(
                  child: FilledButton.tonalIcon(
                    onPressed: _retry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Could not load. Retry'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
