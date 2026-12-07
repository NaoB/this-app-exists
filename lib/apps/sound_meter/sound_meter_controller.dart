import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../harness/app_storage.dart';
import '../../harness/background_work.dart';
import 'level_processor.dart';
import 'meter_backend.dart';

enum MeterStatus { idle, running, paused, denied, error }

/// Whole-dB display value, or `--` when there is no reading yet.
String formatDb(double? value) =>
    value == null ? '--' : value.clamp(0, 199).toStringAsFixed(0);

/// Glue between the device backend, the pure [LevelProcessor] and the UI.
///
/// Lives longer than the page (see `soundMeterSession`), so measuring keeps
/// going when the page is closed or the app is in the background.
class SoundMeterController extends ChangeNotifier {
  /// How often the notification text is refreshed while measuring.
  static const notificationInterval = Duration(seconds: 1);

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
  bool _settingsLoaded = false;
  DateTime? _lastNotification;

  DateTime get now => _clock();

  double get calibration => processor.calibration;
  double get threshold => processor.threshold;
  ResponseSpeed get response => processor.response;
  bool get isRunning => status == MeterStatus.running;

  /// Set when measuring works on the page but not in the background.
  String? get backgroundError => isRunning ? backend.backgroundError : null;

  /// Loads saved settings once; later calls are no-ops.
  Future<void> loadSettings() async {
    if (_settingsLoaded) return;
    _settingsLoaded = true;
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
      _lastNotification = null;
      final samples = await backend.start();
      _subscription = samples.listen(
        _onSample,
        onError: (_) => _fail(),
      );
      status = MeterStatus.running;
      setBackgroundWork(storage.appId, active: true);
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
    if (_lastNotification == null ||
        now.difference(_lastNotification!) >= notificationInterval) {
      _lastNotification = now;
      unawaited(backend.updateNotification(notificationText));
    }
    _notify();
  }

  /// Live summary shown in the notification, e.g. `62 dB · Leq 58 · Peak 71`.
  String get notificationText => '${formatDb(processor.level)} dB'
      ' · Leq ${formatDb(processor.leq)}'
      ' · Peak ${formatDb(processor.peak)}';

  Future<void> pause() async {
    // Update the UI and stop the mic right away, then tidy up the stream.
    final subscription = _subscription;
    _subscription = null;
    status = MeterStatus.paused;
    setBackgroundWork(storage.appId, active: false);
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
    setBackgroundWork(storage.appId, active: false);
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
    setBackgroundWork(storage.appId, active: false);
    unawaited(_subscription?.cancel());
    unawaited(backend.dispose());
    super.dispose();
  }
}
