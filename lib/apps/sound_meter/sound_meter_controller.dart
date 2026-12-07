import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../harness/app_storage.dart';
import 'level_processor.dart';
import 'meter_backend.dart';

enum MeterStatus { idle, running, paused, denied, error }

/// Glue between the device backend, the pure [LevelProcessor] and the UI.
class SoundMeterController extends ChangeNotifier {
  SoundMeterController({
    required this.backend,
    required this.storage,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final MeterBackend backend;
  final AppStorage storage;
  final DateTime Function() _clock;
  final LevelProcessor processor = LevelProcessor();

  MeterStatus status = MeterStatus.idle;
  StreamSubscription<LevelSample>? _subscription;
  bool _disposed = false;

  double get calibration => processor.calibration;
  double get threshold => processor.threshold;
  ResponseSpeed get response => processor.response;
  bool get isRunning => status == MeterStatus.running;

  Future<void> loadSettings() async {
    processor.calibration = await storage.getDouble('calibration') ?? 0;
    processor.threshold = await storage.getDouble('threshold') ?? 85;
    final speed = await storage.getString('response');
    processor.response = ResponseSpeed.values.firstWhere(
      (r) => r.name == speed,
      orElse: () => ResponseSpeed.fast,
    );
    _notify();
  }

  Future<void> start() async {
    if (isRunning) return;
    try {
      if (!await backend.requestPermissions()) {
        status = MeterStatus.denied;
        _notify();
        return;
      }
      final samples = await backend.start();
      _subscription = samples.listen(
        _onSample,
        onError: (_) => _fail(),
      );
      status = MeterStatus.running;
    } catch (_) {
      await _fail();
      return;
    }
    _notify();
  }

  void _onSample(LevelSample sample) {
    final now = _clock();
    processor.add(sample, now);
    if (processor.shouldAlert(now)) unawaited(backend.vibrate());
    _notify();
  }

  Future<void> pause() async {
    // Update the UI and stop the mic right away, then tidy up the stream.
    final subscription = _subscription;
    _subscription = null;
    status = MeterStatus.paused;
    _notify();
    await backend.stop();
    await subscription?.cancel();
  }

  Future<void> _fail() async {
    await _subscription?.cancel();
    _subscription = null;
    try {
      await backend.stop();
    } catch (_) {
      // Already failing: nothing more to do.
    }
    status = MeterStatus.error;
    _notify();
  }

  void reset() {
    processor.reset();
    _notify();
  }

  void setCalibration(double value) {
    processor.calibration = value;
    unawaited(storage.setDouble('calibration', value));
    _notify();
  }

  void setThreshold(double value) {
    processor.threshold = value;
    unawaited(storage.setDouble('threshold', value));
    _notify();
  }

  void setResponse(ResponseSpeed value) {
    processor.response = value;
    unawaited(storage.setString('response', value.name));
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    unawaited(backend.dispose());
    super.dispose();
  }
}
