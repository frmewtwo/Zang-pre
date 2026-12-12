import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logging/app_logger.dart';
import 'frame_timing_probe.dart';

/// Benchmark-only observation of vertical scroll sessions. The frame probe
/// associates delayed timing callbacks with the engine frame timestamp.
class FrameBenchScrollScope extends StatefulWidget {
  const FrameBenchScrollScope({super.key, required this.child});

  final Widget child;

  @override
  State<FrameBenchScrollScope> createState() => _FrameBenchScrollScopeState();
}

class _FrameBenchScrollScopeState extends State<FrameBenchScrollScope> {
  BuildContext? _scrollContext;

  String _scene(BuildContext context) {
    String? scene;
    context.visitAncestorElements((element) {
      final name = element.widget.runtimeType.toString();
      if (name == 'SettingsScaffold' || name.endsWith('Screen')) {
        scene = name;
        return false;
      }
      return true;
    });
    return scene ?? 'unknown-scroll';
  }

  bool _observe(ScrollNotification event) {
    if (event.metrics.axis != Axis.vertical) return false;
    final context = event.context;
    final probe = FrameTimingProbe.active;
    if (context == null || !context.mounted || probe == null) return false;
    if (event is ScrollEndNotification) {
      if (identical(_scrollContext, context)) {
        _scrollContext = null;
        probe.markScene('idle');
      }
    } else if (event is ScrollStartNotification ||
        (event is ScrollUpdateNotification && _scrollContext == null)) {
      _scrollContext = context;
      probe.markScene(_scene(context));
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(
    onNotification: _observe,
    child: widget.child,
  );
}

/// A plain Flutter list, with no app bootstrap, providers, media, artwork or
/// glass. It uses the same Android host, engine, build mode and instrumentation
/// as the other variants, allowing a controlled baseline.
class MinimalBenchmarkApp extends StatelessWidget {
  const MinimalBenchmarkApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: FrameBenchScrollScope(child: MinimalBenchmarkScreen()),
  );
}

class MinimalBenchmarkScreen extends StatelessWidget {
  const MinimalBenchmarkScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Zangetsu · minimal benchmark'),
      actions: [
        IconButton(
          tooltip: 'Copy benchmark log',
          icon: const Icon(Icons.copy),
          onPressed: () async {
            await Clipboard.setData(
              ClipboardData(text: AppLogger.instance.contents),
            );
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Benchmark log copied')),
              );
            }
          },
        ),
      ],
    ),
    body: ListView.builder(
      itemExtent: 64,
      itemCount: 2000,
      itemBuilder: (_, index) => ListTile(title: Text('Benchmark row $index')),
    ),
  );
}
