import 'package:flutter/material.dart';

import 'mini_app.dart';

/// Home screen: lists the mini apps and opens them.
class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.apps});

  final List<MiniApp> apps;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('This App Exists')),
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: apps.length,
        separatorBuilder: (context, index) => const SizedBox(height: 12),
        itemBuilder: (context, index) => _MiniAppTile(app: apps[index]),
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
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: app.builder),
        ),
      ),
    );
  }
}
