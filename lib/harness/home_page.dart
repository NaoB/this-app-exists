import 'package:flutter/material.dart';

import 'background_work.dart';
import 'mini_app.dart';
import 'navigation.dart';

/// Home screen: lists the mini apps and opens them.
class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.apps});

  final List<MiniApp> apps;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: backgroundWork,
      // While a mini app works in the background, Back hides the app
      // instead of closing it (closing would stop that work).
      builder: (context, working, child) => PopScope(
        canPop: working.isEmpty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) minimizeApp();
        },
        child: child!,
      ),
      child: Scaffold(
        appBar: AppBar(title: const Text('This App Exists')),
        body: ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: apps.length,
          separatorBuilder: (context, index) => const SizedBox(height: 12),
          itemBuilder: (context, index) => _MiniAppTile(app: apps[index]),
        ),
      ),
    );
  }
}

class _MiniAppTile extends StatelessWidget {
  const _MiniAppTile({required this.app});

  final MiniApp app;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: CircleAvatar(
          backgroundColor: colors.primaryContainer,
          foregroundColor: colors.onPrimaryContainer,
          child: Icon(app.icon),
        ),
        title: Text(app.title),
        subtitle: Text(app.description),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(miniAppRoute(app)),
      ),
    );
  }
}
