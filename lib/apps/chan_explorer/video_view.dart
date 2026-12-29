import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'chan_session.dart';
import 'models.dart';

/// Plays a video in a loop while its page is the [active] one.
class VideoView extends StatefulWidget {
  const VideoView({
    super.key,
    required this.session,
    required this.media,
    required this.active,
    required this.showControls,
    required this.onTap,
  });

  final ChanSession session;
  final ChanMedia media;
  final bool active;
  final bool showControls;
  final VoidCallback onTap;

  @override
  State<VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<VideoView> {
  VideoPlayerController? _player;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_applyVolume);
    if (widget.active) _start();
  }

  @override
  void didUpdateWidget(VideoView old) {
    super.didUpdateWidget(old);
    // Only one player at a time: phones have few video decoders.
    if (widget.active && !old.active) _start();
    if (!widget.active && old.active) _stop();
  }

  @override
  void dispose() {
    widget.session.removeListener(_applyVolume);
    _player?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final file = widget.session.localFile(widget.media);
    final player = _player = file == null
        ? VideoPlayerController.networkUrl(Uri.parse(widget.media.url))
        : VideoPlayerController.file(file);
    _failed = false;
    try {
      await player.initialize();
      if (_player != player) return;
      await player.setLooping(true);
      await player.setVolume(widget.session.muted ? 0 : 1);
      await player.play();
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted && _player == player) setState(() => _failed = true);
    }
  }

  void _stop() {
    _player?.dispose();
    _player = null;
  }

  void _retry() {
    _stop();
    setState(() => _failed = false);
    _start();
  }

  void _applyVolume() {
    final player = _player;
    if (player == null || !player.value.isInitialized) return;
    final volume = widget.session.muted ? 0.0 : 1.0;
    if (player.value.volume != volume) player.setVolume(volume);
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;
    final ready = player != null && player.value.isInitialized;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (ready)
            Center(
              child: AspectRatio(
                aspectRatio: player.value.aspectRatio,
                child: VideoPlayer(player),
              ),
            )
          else
            Image(
              image: widget.session.thumbnail(widget.media),
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            ),
          if (_failed)
            Center(
              child: FilledButton.tonalIcon(
                onPressed: _retry,
                icon: const Icon(Icons.refresh),
                label: const Text('Could not play. Retry'),
              ),
            )
          else if (!ready)
            const Center(child: CircularProgressIndicator()),
          if (ready && widget.showControls)
            Align(
              alignment: Alignment.bottomCenter,
              child: _controls(player),
            ),
        ],
      ),
    );
  }

  Widget _controls(VideoPlayerController player) => ColoredBox(
        color: Colors.black54,
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              ValueListenableBuilder(
                valueListenable: player,
                builder: (_, value, __) => IconButton(
                  tooltip: value.isPlaying ? 'Pause' : 'Play',
                  color: Colors.white,
                  icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
                  onPressed: value.isPlaying ? player.pause : player.play,
                ),
              ),
              Expanded(
                child: VideoProgressIndicator(
                  player,
                  allowScrubbing: true,
                  padding: const EdgeInsets.symmetric(vertical: 20),
                ),
              ),
              ListenableBuilder(
                listenable: widget.session,
                builder: (_, __) => IconButton(
                  tooltip: widget.session.muted ? 'Unmute' : 'Mute',
                  color: Colors.white,
                  icon: Icon(widget.session.muted
                      ? Icons.volume_off
                      : Icons.volume_up),
                  onPressed: () =>
                      widget.session.setMuted(!widget.session.muted),
                ),
              ),
            ],
          ),
        ),
      );
}
