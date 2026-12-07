import 'dart:math';

import 'package:flutter/material.dart';

void main() => runApp(const HelloApp());

class HelloApp extends StatelessWidget {
  const HelloApp({super.key, this.random});

  /// Injectable for tests.
  final Random? random;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Works On My Machine',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: ExcusePage(random: random),
    );
  }
}

const excuses = <String>[
  'It works on my machine.',
  'That\'s not a bug, it\'s an undocumented feature.',
  'Must be a caching issue.',
  'It worked in staging.',
  'Someone must have changed the config.',
  'The tests were passing yesterday.',
  'That code was written by a previous version of me.',
  'It\'s a known issue in the framework.',
  'I can\'t reproduce it.',
  'This app was built without a computer, so technically nothing is my fault.',
];

class ExcusePage extends StatefulWidget {
  const ExcusePage({super.key, this.random});

  final Random? random;

  @override
  State<ExcusePage> createState() => _ExcusePageState();
}

class _ExcusePageState extends State<ExcusePage> {
  late final Random _random = widget.random ?? Random();
  int _index = 0;
  int _count = 0;

  void _next() {
    setState(() {
      var next = _index;
      while (next == _index) {
        next = _random.nextInt(excuses.length);
      }
      _index = next;
      _count++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Works On My Machine')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bug_report, size: 72, color: theme.colorScheme.primary),
              const SizedBox(height: 24),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: Text(
                  excuses[_index],
                  key: ValueKey(_index),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              const SizedBox(height: 16),
              Text('Excuses used: $_count', style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _next,
        icon: const Icon(Icons.refresh),
        label: const Text('Another one'),
      ),
    );
  }
}
