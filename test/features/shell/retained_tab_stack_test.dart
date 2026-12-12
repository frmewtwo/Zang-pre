import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/features/shell/retained_tab_stack.dart';

class _Page extends StatefulWidget {
  const _Page({super.key, required this.onTick});

  final VoidCallback onTick;

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..addListener(widget.onTick);

  final ScrollController scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _animation.repeat();
  }

  @override
  void dispose() {
    _animation.dispose();
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView.builder(
    controller: scroll,
    itemCount: 50,
    itemExtent: 60,
    itemBuilder: (_, i) => Text('Item $i'),
  );
}

void main() {
  testWidgets('only the selected tab ticks and scroll state survives switches', (
    tester,
  ) async {
    var firstTicks = 0;
    var secondTicks = 0;
    final firstKey = GlobalKey<_PageState>();
    final secondKey = GlobalKey<_PageState>();
    final first = _Page(key: firstKey, onTick: () => firstTicks++);
    final second = _Page(key: secondKey, onTick: () => secondTicks++);

    Widget page(int index, {bool reordered = false}) => MaterialApp(
      home: Scaffold(
        body: RetainedTabStack(
          index: index,
          children: reordered ? [second, first] : [first, second],
        ),
      ),
    );

    await tester.pumpWidget(page(0));
    await tester.pump(const Duration(milliseconds: 100));
    final firstBefore = firstTicks;
    final secondBefore = secondTicks;
    await tester.pump(const Duration(milliseconds: 100));
    expect(firstTicks, greaterThan(firstBefore));
    expect(secondTicks, secondBefore);

    final original = firstKey.currentState!;
    original.scroll.jumpTo(480);
    await tester.pump();
    await tester.pumpWidget(page(1));
    await tester.pump(const Duration(milliseconds: 100));
    final hiddenTicks = firstTicks;
    final visibleTicks = secondTicks;
    await tester.pump(const Duration(milliseconds: 100));
    expect(firstTicks, hiddenTicks);
    expect(secondTicks, greaterThan(visibleTicks));

    await tester.pumpWidget(page(1, reordered: true));
    await tester.pump(const Duration(milliseconds: 100));
    expect(firstKey.currentState, same(original));
    expect(original.scroll.offset, 480);
    final resumed = firstTicks;
    await tester.pump(const Duration(milliseconds: 100));
    expect(firstTicks, greaterThan(resumed));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
