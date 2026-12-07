import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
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

  /// Updates the text of the "measuring" notification.
  Future<void> updateNotification(String text);

  /// Why background measuring could not start (null when it is fine).
  String? get backgroundError;

  Future<void> dispose();
}

/// Message sent by the background task when the notification is tapped.
const _openMessage = 'sound_meter.open';

/// Entry point of the foreground-service isolate. Its only job is to relay
/// notification taps to the app; the measuring itself stays in the app.
@pragma('vm:entry-point')
void soundMeterTaskCallback() {
  FlutterForegroundTask.setTaskHandler(_NotificationTapRelay());
}

class _NotificationTapRelay extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}

  @override
  void onNotificationPressed() =>
      FlutterForegroundTask.sendDataToMain(_openMessage);
}

/// Real implementation: mic via `record`, background via a foreground
/// service (`flutter_foreground_task`), alerts via `vibration`.
class DeviceMeterBackend implements MeterBackend {
  DeviceMeterBackend({this.onOpenRequested});

  /// Called when the user taps the notification (app brought to front).
  final VoidCallback? onOpenRequested;

  static const _sampleRate = 44100;
  static const _title = 'Sound meter';

  final AudioRecorder _recorder = AudioRecorder();
  bool _serviceStarted = false;
  bool _listeningToTask = false;

  @override
  String? backgroundError;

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

  void _onTaskData(Object data) {
    if (data == _openMessage) onOpenRequested?.call();
  }

  Future<void> _startForegroundService() async {
    backgroundError = null;
    if (!_listeningToTask) {
      FlutterForegroundTask.initCommunicationPort();
      FlutterForegroundTask.addTaskDataCallback(_onTaskData);
      _listeningToTask = true;
    }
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
        // Swiping the app away stops measuring.
        stopWithTask: true,
      ),
    );
    if (await FlutterForegroundTask.isRunningService) {
      _serviceStarted = true;
      return;
    }
    try {
      final result = await FlutterForegroundTask.startService(
        serviceTypes: [ForegroundServiceTypes.microphone],
        notificationTitle: _title,
        notificationText: 'Starting…',
        callback: soundMeterTaskCallback,
      );
      _serviceStarted = result is ServiceRequestSuccess;
      backgroundError = switch (result) {
        ServiceRequestFailure(:final error) => '$error',
        _ => null,
      };
    } catch (e) {
      _serviceStarted = false;
      backgroundError = '$e';
    }
    if (backgroundError != null) {
      final notif = await FlutterForegroundTask.checkNotificationPermission();
      backgroundError = '$backgroundError (notifications: ${notif.name})';
    }
  }

  @override
  Future<void> updateNotification(String text) async {
    if (!_serviceStarted) return;
    await FlutterForegroundTask.updateService(
      notificationTitle: _title,
      notificationText: text,
    );
  }

  @override
  Future<void> stop() async {
    if (await _recorder.isRecording()) await _recorder.stop();
    if (_serviceStarted) {
      _serviceStarted = false;
      await FlutterForegroundTask.stopService();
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
    if (_listeningToTask) {
      FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
      _listeningToTask = false;
    }
    await _recorder.dispose();
  }
}
