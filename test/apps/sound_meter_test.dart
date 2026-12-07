import 'dart:async';
import 'dart:typed_data';

import 'package:android_hello/apps/sound_meter/level_processor.dart';
import 'package:android_hello/apps/sound_meter/meter_backend.dart';
import 'package:android_hello/apps/sound_meter/sound_meter.dart';
import 'package:android_hello/apps/sound_meter/sound_meter_controller.dart';
import 'package:android_hello/harness/app_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeBackend implements MeterBackend {
  FakeBackend({this.granted = true});

  final bool granted;
  final samples = StreamController<LevelSample>.broadcast();
  int vibrations = 0;
  bool running = false;
  final notifications = <String>[];

  @override
  Future<bool> requestPermissions() async => granted;

  @override
  Future<Stream<LevelSample>> start() async {
    running = true;
    return samples.stream;
  }

  @override
  Future<void> stop() async => running = false;

  @override
  Future<void> vibrate() async => vibrations++;

  @override
  Future<void> updateNotification(String text) async => notifications.add(text);

  @override
  String? backgroundError;

  @override
  Future<void> dispose() async => running = false;
}

/// [dbfs] for 100 ms.
LevelSample sample(double dbfs) =>
    LevelSample(dbfs: dbfs, duration: const Duration(milliseconds: 100));

void main() {
  group('pcm16ToDbfs', () {
    test('full-scale square wave is ~0 dBFS', () {
      final data = ByteData(200);
      for (var i = 0; i < 100; i++) {
        data.setInt16(i * 2, i.isEven ? 32767 : -32768, Endian.little);
      }
      expect(pcm16ToDbfs(data.buffer.asUint8List()), closeTo(0, 0.01));
    });

    test('silence and empty input hit the floor', () {
      expect(pcm16ToDbfs(Uint8List(100)), -100);
      expect(pcm16ToDbfs(Uint8List(0)), -100);
    });

    test('half amplitude is ~-6 dBFS', () {
      final data = ByteData(200);
      for (var i = 0; i < 100; i++) {
        data.setInt16(i * 2, i.isEven ? 16384 : -16384, Endian.little);
      }
      expect(pcm16ToDbfs(data.buffer.asUint8List()), closeTo(-6.02, 0.01));
    });
  });

  group('LevelProcessor', () {
    final t0 = DateTime(2026, 1, 1, 12);

    test('steady signal: level, peak and Leq all match', () {
      final p = LevelProcessor();
      for (var i = 0; i < 50; i++) {
        p.add(sample(-30), t0.add(Duration(milliseconds: 100 * i)));
      }
      expect(p.level, closeTo(60, 0.01));
      expect(p.peak, closeTo(60, 0.01));
      expect(p.leq, closeTo(60, 0.01));
    });

    test('calibration shifts every value', () {
      final p = LevelProcessor()..add(sample(-30), t0);
      p.calibration = 5;
      expect(p.level, closeTo(65, 0.01));
      expect(p.peak, closeTo(65, 0.01));
      expect(p.leq, closeTo(65, 0.01));
    });

    test('Leq is an energy average, not an arithmetic one', () {
      final p = LevelProcessor()
        ..add(sample(-30), t0) // 60 dB
        ..add(sample(-20), t0.add(const Duration(milliseconds: 100))); // 70 dB
      // 10*log10((10^6 + 10^7) / 2) ≈ 67.4
      expect(p.leq, closeTo(67.4, 0.05));
    });

    test('slow response reacts more slowly than fast', () {
      final fast = LevelProcessor()..response = ResponseSpeed.fast;
      final slow = LevelProcessor()..response = ResponseSpeed.slow;
      for (final p in [fast, slow]) {
        p.add(sample(-60), t0);
        p.add(sample(-20), t0.add(const Duration(milliseconds: 100)));
      }
      expect(fast.level!, greaterThan(slow.level!));
    });

    test('peak holds, then follows the signal after the hold time', () {
      final p = LevelProcessor()
        ..add(sample(-10), t0)
        ..add(sample(-40), t0.add(const Duration(seconds: 1)));
      expect(p.peak, closeTo(80, 0.01));
      p.add(sample(-40), t0.add(const Duration(seconds: 4)));
      expect(p.peak, closeTo(50, 0.01));
    });

    test('history keeps one point per second, within the window', () {
      final p = LevelProcessor(historyWindow: const Duration(seconds: 10));
      for (var i = 0; i < 200; i++) {
        p.add(sample(-30), t0.add(Duration(milliseconds: 100 * i)));
      }
      // 20 s of audio, 10 s window: ~10 closed one-second buckets.
      expect(p.history.length, inInclusiveRange(9, 11));
      expect(p.history.last.level, closeTo(60, 0.01));
    });

    test('alerts above threshold, with cooldown', () {
      final p = LevelProcessor()..threshold = 70;
      p.add(sample(-30), t0); // 60 dB
      expect(p.shouldAlert(t0), isFalse);
      p.reset();
      p.add(sample(-10), t0); // 80 dB
      expect(p.shouldAlert(t0), isTrue);
      expect(p.shouldAlert(t0.add(const Duration(seconds: 2))), isFalse);
      expect(p.shouldAlert(t0.add(const Duration(seconds: 6))), isTrue);
    });

    test('reset clears measurements', () {
      final p = LevelProcessor()..add(sample(-30), t0);
      p.reset();
      expect(p.level, isNull);
      expect(p.peak, isNull);
      expect(p.leq, isNull);
      expect(p.history, isEmpty);
    });
  });

  group('SoundMeterController', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('refreshes the notification at most once per second', () async {
      var now = DateTime(2026, 1, 1, 12);
      final backend = FakeBackend();
      final controller = SoundMeterController(
        backend: backend,
        storage: AppStorage('sound_meter_test'),
        clock: () => now,
      );
      await controller.start();

      // 25 samples, 100 ms apart = 2.4 s -> notifications at 0 s, 1 s, 2 s.
      for (var i = 0; i < 25; i++) {
        backend.samples.add(sample(-30));
        await Future<void>.delayed(Duration.zero);
        now = now.add(const Duration(milliseconds: 100));
      }
      expect(backend.notifications.length, 3);
      expect(backend.notifications.last, '60 dB · Leq 60 · Peak 60');

      controller.dispose();
    });
  });

  group('SoundMeterPage', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final now = DateTime(2026, 1, 1, 12);

    Future<(FakeBackend, SoundMeterController)> pumpPage(
      WidgetTester tester, {
      bool granted = true,
    }) async {
      final backend = FakeBackend(granted: granted);
      final controller = SoundMeterController(
        backend: backend,
        storage: AppStorage('sound_meter_test'),
        clock: () => now,
      );
      await tester.pumpWidget(MaterialApp(
        home: SoundMeterPage(controller: controller),
      ));
      await tester.pumpAndSettle();
      return (backend, controller);
    }

    String levelText(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const Key('sound_meter.level'))).data!;

    testWidgets('shows the live level once started', (tester) async {
      final (backend, _) = await pumpPage(tester);
      expect(levelText(tester), '--');

      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(backend.running, isTrue);
      expect(find.text('Pause'), findsOneWidget);

      backend.samples.add(sample(-30));
      await tester.pump();
      expect(levelText(tester), '60');

      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(backend.running, isFalse);
      expect(find.text('Start'), findsOneWidget);
    });

    testWidgets('keeps measuring after the page is closed', (tester) async {
      final (backend, controller) = await pumpPage(tester);
      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(find.textContaining('background'), findsOneWidget);

      // Close the page.
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      expect(backend.running, isTrue);

      backend.samples.add(sample(-30));
      await tester.pump();
      expect(controller.processor.level, closeTo(60, 0.01));

      // Reopening shows the ongoing session.
      await tester.pumpWidget(MaterialApp(
        home: SoundMeterPage(controller: controller),
      ));
      await tester.pump();
      expect(levelText(tester), '60');
      expect(find.text('Pause'), findsOneWidget);
    });

    testWidgets('shows why background measuring is unavailable',
        (tester) async {
      final (backend, _) = await pumpPage(tester);
      backend.backgroundError = 'ServiceTimeoutException';
      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(
        find.textContaining('Background measuring unavailable'),
        findsOneWidget,
      );
    });

    testWidgets('vibrates above the threshold', (tester) async {
      final (backend, _) = await pumpPage(tester);
      await tester.tap(find.text('Start'));
      await tester.pump();

      backend.samples.add(sample(-5)); // 85 dB: equal to threshold, no alert
      backend.samples.add(sample(0)); // 90 dB: above
      await tester.pump();
      expect(backend.vibrations, 1);
    });

    testWidgets('explains when the mic permission is denied', (tester) async {
      await pumpPage(tester, granted: false);
      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(find.textContaining('permission'), findsOneWidget);
    });

    testWidgets('settings sheet opens', (tester) async {
      await pumpPage(tester);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Calibration'), findsOneWidget);
      expect(find.textContaining('Alert threshold'), findsOneWidget);
    });
  });
}
