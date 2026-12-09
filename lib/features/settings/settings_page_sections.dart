import 'package:flutter/material.dart';

import '../../core/ui/settings_search_target.dart';
import '../../core/ui/settings_widgets.dart';

/// Identifies a control independently of its translated title.
class SettingsAnchoredRow extends StatelessWidget {
  const SettingsAnchoredRow({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) => SettingsSearchTarget.reveal(
    context,
    '',
    (_) => child,
    id: id,
    onlyById: true,
  );
}

/// Select controls by ID while leaving their platform and preference guards
/// with the controls. A section with no available controls is omitted.
class SettingsPageSections {
  SettingsPageSections(Iterable<Widget> legacyGroups)
    : _rows = {
        for (final card in legacyGroups.whereType<SettingsCard>())
          for (final row in card.children.whereType<SettingsAnchoredRow>())
            row.id: row,
      };

  final Map<String, SettingsAnchoredRow> _rows;

  List<Widget> section(String label, List<String> ids, {String? id}) {
    final rows = [for (final key in ids) ?_rows[key]];
    if (rows.isEmpty) return const [];
    return [
      SettingsSectionLabel(label, searchId: id),
      SettingsCard(children: rows),
    ];
  }
}
