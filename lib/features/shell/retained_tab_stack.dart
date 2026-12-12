import 'package:flutter/widgets.dart';

/// Keep the navigation state of visited pages without running invisible
/// animations on the UI isolate. Timers and data subscriptions remain under
/// their existing lifecycle owners; switching tabs never disposes a page.
class RetainedTabStack extends StatelessWidget {
  const RetainedTabStack({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => IndexedStack(
    index: index,
    children: [
      for (var i = 0; i < children.length; i++)
        TickerMode(
          // Preserve the caller's page identity when tabs are reordered.
          key: ValueKey(children[i].key ?? i),
          enabled: i == index,
          child: children[i],
        ),
    ],
  );
}
