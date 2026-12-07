import 'package:flutter/material.dart';

/// Description of a mini app hosted by the harness.
///
/// Each mini app exposes one of these from its own folder in `lib/apps/`,
/// and gets listed by adding it to `registry.dart`.
class MiniApp {
  const MiniApp({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.builder,
  });

  /// Stable, unique, snake_case identifier (also used as a storage namespace).
  final String id;

  final String title;

  /// One short line shown on the home screen.
  final String description;

  final IconData icon;

  /// Builds the mini app's main page.
  final WidgetBuilder builder;
}
