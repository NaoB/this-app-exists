import 'package:flutter/material.dart';

import 'harness/home_page.dart';
import 'harness/navigation.dart';
import 'harness/registry.dart';

void main() => runApp(const HarnessApp());

class HarnessApp extends StatelessWidget {
  const HarnessApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: harnessNavigatorKey,
      title: 'This App Exists',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: HomePage(apps: miniApps),
    );
  }
}
