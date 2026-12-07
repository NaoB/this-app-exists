import 'dart:math' as math;

/// Meter response, as on real sound level meters.
enum ResponseSpeed {
  fast(Duration(milliseconds: 125)),
  slow(Duration(seconds: 1));

  const ResponseSpeed(this.timeConstant);

  final Duration timeConstant;
}

/// One audio chunk measured by the mic.
class LevelSample {
  const LevelSample({required this.dbfs, required this.duration});

  /// RMS level of the chunk, in dBFS (0 = full scale, negative below).
  final double dbfs;

  /// Audio duration covered by the chunk.
  final Duration duration;
}

/// One point of the history chart: the Leq of one second of audio.
class HistoryPoint {
  const HistoryPoint(this.time, this.level);

  final DateTime time;

  /// Uncalibrated level (see [LevelProcessor.baseOffset]).
  final double level;
}

/// Converts 16-bit little-endian PCM bytes to an RMS level in dBFS.
///
/// Returns [floor] for silence or empty input.
double pcm16ToDbfs(List<int> bytes, {double floor = -100}) {
  final sampleCount = bytes.length ~/ 2;
  if (sampleCount == 0) return floor;
  var sumSquares = 0.0;
  for (var i = 0; i < sampleCount; i++) {
    var value = bytes[2 * i] | (bytes[2 * i + 1] << 8);
    if (value >= 0x8000) value -= 0x10000;
    sumSquares += value * value;
  }
  final rms = math.sqrt(sumSquares / sampleCount);
  if (rms <= 0) return floor;
  return math.max(floor, 20 * math.log(rms / 32768) / math.ln10);
}

double _toEnergy(double db) => math.pow(10, db / 10).toDouble();

double _toDb(double energy) =>
    energy <= 0 ? double.negativeInfinity : 10 * math.log(energy) / math.ln10;

/// Pure sound-level logic: time weighting, peak hold, Leq, history, alerts.
///
/// Internally everything is stored *uncalibrated* (dBFS + [baseOffset]);
/// [calibration] is added on read, so changing it updates every value live.
class LevelProcessor {
  LevelProcessor({
    this.historyWindow = const Duration(minutes: 5),
    this.peakHoldTime = const Duration(seconds: 3),
    this.alertCooldown = const Duration(seconds: 5),
  });

  /// Rough dBFS → dB SPL mapping for phone mics. Fine-tuned by [calibration].
  static const double baseOffset = 90;

  final Duration historyWindow;
  final Duration peakHoldTime;
  final Duration alertCooldown;

  double calibration = 0;
  double threshold = 85;
  ResponseSpeed response = ResponseSpeed.fast;

  double? _weightedEnergy;
  double? _peak;
  DateTime? _peakTime;
  double _leqEnergy = 0;
  int _leqMicros = 0;
  DateTime? _lastAlert;

  DateTime? _bucketStart;
  double _bucketEnergy = 0;
  int _bucketMicros = 0;
  final List<HistoryPoint> _history = [];

  /// Time-weighted level (Fast/Slow), calibrated. Null before the first sample.
  double? get level =>
      _weightedEnergy == null ? null : _toDb(_weightedEnergy!) + calibration;

  /// Highest instantaneous level of the last [peakHoldTime], calibrated.
  double? get peak => _peak == null ? null : _peak! + calibration;

  /// Energy-average level since the last reset, calibrated.
  double? get leq =>
      _leqMicros == 0 ? null : _toDb(_leqEnergy / _leqMicros) + calibration;

  /// One point per second over the last [historyWindow], calibrated.
  List<HistoryPoint> get history => [
        for (final p in _history) HistoryPoint(p.time, p.level + calibration),
      ];

  void add(LevelSample sample, DateTime now) {
    final micros = sample.duration.inMicroseconds;
    if (micros <= 0) return;
    final instant = sample.dbfs + baseOffset;
    final energy = _toEnergy(instant);

    // Exponential time weighting on energy.
    final tau = response.timeConstant.inMicroseconds;
    final alpha = 1 - math.exp(-micros / tau);
    _weightedEnergy = _weightedEnergy == null
        ? energy
        : _weightedEnergy! + alpha * (energy - _weightedEnergy!);

    // Peak hold.
    if (_peak == null ||
        instant >= _peak! ||
        now.difference(_peakTime!) > peakHoldTime) {
      _peak = instant;
      _peakTime = now;
    }

    // Session Leq.
    _leqEnergy += energy * micros;
    _leqMicros += micros;

    // Per-second history buckets.
    final second = DateTime.fromMillisecondsSinceEpoch(
      now.millisecondsSinceEpoch ~/ 1000 * 1000,
    );
    if (_bucketStart != null && second != _bucketStart) _closeBucket();
    _bucketStart = second;
    _bucketEnergy += energy * micros;
    _bucketMicros += micros;

    final cutoff = now.subtract(historyWindow);
    _history.removeWhere((p) => p.time.isBefore(cutoff));
  }

  void _closeBucket() {
    if (_bucketMicros > 0 && _bucketStart != null) {
      _history.add(
        HistoryPoint(_bucketStart!, _toDb(_bucketEnergy / _bucketMicros)),
      );
    }
    _bucketEnergy = 0;
    _bucketMicros = 0;
  }

  /// True when the level is above [threshold] and the last alert is older
  /// than [alertCooldown]. Records the alert when it returns true.
  bool shouldAlert(DateTime now) {
    final current = level;
    if (current == null || current <= threshold) return false;
    if (_lastAlert != null && now.difference(_lastAlert!) < alertCooldown) {
      return false;
    }
    _lastAlert = now;
    return true;
  }

  /// Clears everything measured (settings are kept).
  void reset() {
    _weightedEnergy = null;
    _peak = null;
    _peakTime = null;
    _leqEnergy = 0;
    _leqMicros = 0;
    _lastAlert = null;
    _bucketStart = null;
    _bucketEnergy = 0;
    _bucketMicros = 0;
    _history.clear();
  }
}
