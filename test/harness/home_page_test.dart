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
}
