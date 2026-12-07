import 'dart:math';

import 'package:android_hello/apps/works_on_my_machine/works_on_my_machine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tapping the button shows a new excuse', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ExcusePage(random: Random(42))));

    expect(find.text(excuses.first), findsOneWidget);
    expect(find.text('Excuses used: 0'), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();

    expect(find.text('Excuses used: 1'), findsOneWidget);
    expect(find.text(excuses.first), findsNothing);
  });
}
