import 'package:flutter/material.dart';

import '../../harness/app_storage.dart';
import '../../harness/mini_app.dart';
import '../../harness/navigation.dart';
import 'history_chart.dart';
import 'level_processor.dart';
import 'meter_backend.dart';
import 'sound_meter_controller.dart';

final soundMeterApp = MiniApp(
  id: 'sound_meter',
  title: 'Sound Meter',
  description: 'Live dB level, 5-minute history, loudness alerts.',
  icon: Icons.graphic_eq,
  builder: (_) => const SoundMeterPage(),
);

SoundMeterController? _session;

/// The one measuring session of the app. It outlives the page, so measuring
/// continues after the page is closed (until Pause, or the app is swiped away).
SoundMeterController get soundMeterSession => _session ??= SoundMeterController(
      backend: DeviceMeterBackend(
        onOpenRequested: () => openMiniApp(soundMeterApp),
      ),
      storage: AppStorage(soundMeterApp.id),
    );

class SoundMeterPage extends StatefulWidget {
  const SoundMeterPage({super.key, this.controller});

  /// Injectable for tests. Defaults to the shared [soundMeterSession].
  final SoundMeterController? controller;

  @override
  State<SoundMeterPage> createState() => _SoundMeterPageState();
}

class _SoundMeterPageState extends State<SoundMeterPage> {
  late final SoundMeterController _controller =
      widget.controller ?? soundMeterSession;

  @override
  void initState() {
    super.initState();
    _controller.loadSettings();
  }

  // No dispose of the controller: the session outlives the page on purpose.

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final p = _controller.processor;
        final level = p.level;
        final loud = level != null && level > p.threshold;
        final colors = Theme.of(context).colorScheme;
        final text = Theme.of(context).textTheme;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Sound Meter'),
            actions: [
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.tune),
                onPressed: () => _openSettings(context),
              ),
            ],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 16),
                  _BigReading(level: level, loud: loud),
                  const SizedBox(height: 12),
                  _LevelBar(level: level, peak: p.peak, threshold: p.threshold),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      _Stat(label: 'Peak', value: p.peak),
                      _Stat(label: 'Leq', value: p.leq),
                      _Stat(
                        label: 'Response',
                        text: p.response == ResponseSpeed.fast ? 'Fast' : 'Slow',
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Expanded(
                    child: HistoryChart(
                      points: p.history,
                      threshold: p.threshold,
                      now: _controller.now,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_statusMessage != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        _statusMessage!,
                        textAlign: TextAlign.center,
                        style: text.bodySmall?.copyWith(color: colors.error),
                      ),
                    )
                  else if (_controller.isRunning)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        'Keeps measuring in the background. Pause to stop.',
                        textAlign: TextAlign.center,
                        style: text.bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _controller.isRunning
                              ? _controller.pause
                              : _controller.start,
                          icon: Icon(
                            _controller.isRunning
                                ? Icons.pause
                                : Icons.play_arrow,
                          ),
                          label: Text(_controller.isRunning ? 'Pause' : 'Start'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      IconButton.outlined(
                        tooltip: 'Reset',
                        onPressed: _controller.reset,
                        icon: const Icon(Icons.restart_alt),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String? get _statusMessage => switch (_controller.status) {
        MeterStatus.denied => 'Microphone permission is needed to measure.',
        MeterStatus.error => 'Could not access the microphone.',
        _ when _controller.backgroundError != null =>
          'Background measuring unavailable: ${_controller.backgroundError}',
        _ => null,
      };

  void _openSettings(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _SettingsSheet(controller: _controller),
    );
  }
}

class _BigReading extends StatelessWidget {
  const _BigReading({required this.level, required this.loud});

  final double? level;
  final bool loud;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final color = loud ? colors.error : colors.onSurface;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          formatDb(level),
          key: const Key('sound_meter.level'),
          style: text.displayLarge?.copyWith(
            fontSize: 96,
            fontWeight: FontWeight.w300,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 6),
        Text('dB', style: text.titleLarge?.copyWith(color: colors.onSurfaceVariant)),
      ],
    );
  }
}

/// Thin horizontal bar from 30 to 120 dB, with peak and threshold markers.
class _LevelBar extends StatelessWidget {
  const _LevelBar({
    required this.level,
    required this.peak,
    required this.threshold,
  });

  final double? level;
  final double? peak;
  final double threshold;

  static const _min = 30.0;
  static const _max = 120.0;

  double _t(double db) => ((db - _min) / (_max - _min)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final loud = level != null && level! > threshold;
    return SizedBox(
      height: 14,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                top: 4,
                bottom: 4,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              if (level != null)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 80),
                  left: 0,
                  top: 4,
                  bottom: 4,
                  width: w * _t(level!),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: loud ? colors.error : colors.primary,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              Positioned(
                left: w * _t(threshold) - 1,
                top: 0,
                bottom: 0,
                width: 2,
                child: ColoredBox(color: colors.error.withValues(alpha: 0.6)),
              ),
              if (peak != null)
                Positioned(
                  left: w * _t(peak!) - 1.5,
                  top: 1,
                  bottom: 1,
                  width: 3,
                  child: ColoredBox(color: colors.onSurface),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, this.value, this.text});

  final String label;
  final double? value;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        children: [
          Text(
            label.toUpperCase(),
            style: theme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            text ?? '${formatDb(value)} dB',
            style: theme.titleMedium?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsSheet extends StatelessWidget {
  const _SettingsSheet({required this.controller});

  final SoundMeterController controller;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Response', style: text.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<ResponseSpeed>(
                segments: const [
                  ButtonSegment(
                    value: ResponseSpeed.fast,
                    label: Text('Fast · 125 ms'),
                  ),
                  ButtonSegment(
                    value: ResponseSpeed.slow,
                    label: Text('Slow · 1 s'),
                  ),
                ],
                selected: {controller.response},
                onSelectionChanged: (s) => controller.setResponse(s.first),
              ),
              const SizedBox(height: 20),
              Text(
                'Alert threshold · ${controller.threshold.toStringAsFixed(0)} dB',
                style: text.titleSmall,
              ),
              Slider(
                value: controller.threshold,
                min: 50,
                max: 110,
                divisions: 60,
                label: '${controller.threshold.toStringAsFixed(0)} dB',
                onChanged: controller.setThreshold,
              ),
              Text(
                'Vibrates when the level goes above it (at most every 5 s).',
                style: text.bodySmall,
              ),
              const SizedBox(height: 20),
              Text(
                'Calibration · ${controller.calibration >= 0 ? '+' : ''}'
                '${controller.calibration.toStringAsFixed(1)} dB',
                style: text.titleSmall,
              ),
              Slider(
                value: controller.calibration,
                min: -20,
                max: 20,
                divisions: 80,
                label: controller.calibration.toStringAsFixed(1),
                onChanged: controller.setCalibration,
              ),
              Text(
                'Phone mics differ. Compare with a reference meter and adjust '
                'until both readings match.',
                style: text.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
