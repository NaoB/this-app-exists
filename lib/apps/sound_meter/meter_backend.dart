import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:record/record.dart';
import 'package:vibration/vibration.dart';

import 'level_processor.dart';

/// Everything the sound meter needs from the device. Faked in tests.
abstract class MeterBackend {
  /// Asks for the microphone (and notification) permissions.
  Future<bool> requestPermissions();

  /// Starts the mic and emits one [LevelSample] per audio chunk.
  Future<Stream<LevelSample>> start();

  Future<void> stop();

  Future<void> vibrate();

  Future<void> dispose();
}

/// Real implementation: mic via `record`, screen-off via a foreground
/// service (`flutter_foreground_task`), alerts via `vibration`.
class DeviceMeterBackend implements MeterBackend {
  static const _sampleRate = 44100;

  final AudioRecorder _recorder = AudioRecorder();
  bool _serviceStarted = false;

  @override
  Future<bool> requestPermissions() async {
    final mic = await _recorder.hasPermission();
    if (!mic) return false;
    final notif = await FlutterForegroundTask.checkNotificationPermission();
    if (notif != NotificationPermission.granted) {
      // Not blocking: without it the service runs, the notification is hidden.
      await FlutterForegroundTask.requestNotificationPermission();
    }
    return true;
  }

  @override
  Future<Stream<LevelSample>> start() async {
    await _startForegroundService();
    final bytes = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: _sampleRate,
        numChannels: 1,
        androidConfig: AndroidRecordConfig(
          // No auto-gain / noise suppression: needed for a meaningful level.
          audioSource: AndroidAudioSource.voiceRecognition,
        ),
      ),
    );
    return bytes.map(_toSample);
  }

  LevelSample _toSample(Uint8List chunk) {
    final samples = chunk.length ~/ 2;
    return LevelSample(
      dbfs: pcm16ToDbfs(chunk),
      duration: Duration(microseconds: samples * 1000000 ~/ _sampleRate),
    );
  }

  Future<void> _startForegroundService() async {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'sound_meter',
        channelName: 'Sound meter',
        channelDescription: 'Shown while the sound meter is measuring.',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
        allowAutoRestart: false,
        stopWithTask: true,
      ),
    );
    if (await FlutterForegroundTask.isRunningService) {
      _serviceStarted = true;
      return;
    }
    final result = await FlutterForegroundTask.startService(
      serviceTypes: [ForegroundServiceTypes.microphone],
      notificationTitle: 'Sound meter running',
      notificationText: 'Measuring with the screen off',
    );
    _serviceStarted = result is ServiceRequestSuccess;
  }

  @override
  Future<void> stop() async {
    if (await _recorder.isRecording()) await _recorder.stop();
    if (_serviceStarted) {
      await FlutterForegroundTask.stopService();
      _serviceStarted = false;
    }
  }

  @override
  Future<void> vibrate() async {
    if (await Vibration.hasVibrator()) {
      await Vibration.vibrate(duration: 400);
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _recorder.dispose();
  }
}
