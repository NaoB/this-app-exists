import 'package:android_hello/apps/works_on_my_machine/works_on_my_machine.dart';
import 'package:android_hello/harness/background_work.dart';
import 'package:android_hello/harness/navigation.dart';
import 'package:android_hello/harness/registry.dart';
import 'package:android_hello/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mini app ids are unique', () {
    final ids = miniApps.map((app) => app.id).toList();
    expect(ids.toSet().length, ids.length);
  });

  testWidgets('home lists every mini app', (tester) async {
    await tester.pumpWidget(const HarnessApp());

    for (final app in miniApps) {
      expect(find.text(app.title), findsOneWidget);
    }
  });

  testWidgets('tapping a mini app opens its page', (tester) async {
    await tester.pumpWidget(const HarnessApp());

    final app = miniApps.first;
    await tester.tap(find.text(app.title));
    await tester.pumpAndSettle();

    // The home list is gone and a back button is available.
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.text(app.description), findsNothing);
  });

  testWidgets('openMiniApp opens an app once, even if called twice',
      (tester) async {
    await tester.pumpWidget(const HarnessApp());

    openMiniApp(worksOnMyMachineApp);
    await tester.pumpAndSettle();
    openMiniApp(worksOnMyMachineApp);
    await tester.pumpAndSettle();
    expect(find.byType(ExcusePage), findsOneWidget);

    // A single back press returns home.
    harnessNavigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    expect(find.byType(ExcusePage), findsNothing);
    expect(find.text(worksOnMyMachineApp.title), findsOneWidget);
  });

  testWidgets('Back on home minimizes instead of closing while work runs',
      (tester) async {
    var minimized = 0;
    minimizeApp = () => minimized++;
    addTearDown(() => setBackgroundWork('test_app', active: false));

    await tester.pumpWidget(const HarnessApp());

    // Nothing running: Back closes the app as usual (no minimize).
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(minimized, 0);

    setBackgroundWork('test_app', active: true);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(minimized, 1);
  });
}
