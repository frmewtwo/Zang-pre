import 'package:flutter/material.dart';
import 'package:ming_cute_icons/ming_cute_icons.dart';

import '../../core/ui/nav_prefs.dart';

/// Mobile dock and Settings preview use the same filled glyph in both states.
IconData dockIconFor(DockTab tab) => switch (tab) {
  DockTab.home => MingCuteIcons.mgc_home_3_fill,
  DockTab.myList => MingCuteIcons.mgc_bookmark_fill,
  DockTab.downloads => MingCuteIcons.mgc_download_2_fill,
  DockTab.history => MingCuteIcons.mgc_clock_2_fill,
  DockTab.sources => MingCuteIcons.mgc_plugin_fill,
  DockTab.search => MingCuteIcons.mgc_search_2_fill,
  DockTab.profile => MingCuteIcons.mgc_user_3_fill,
};

/// Balances the visible silhouette inside MingCute's common font box.
double dockIconSizeFor(DockTab tab) => switch (tab) {
  DockTab.myList => 21.0,
  DockTab.sources => 23.5,
  _ => 22.5,
};
