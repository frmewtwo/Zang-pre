import 'package:flutter/material.dart';

import '../../core/theme/app_text.dart';
import '../../core/ui/settings_widgets.dart';
import '../../l10n/l10n.dart';

/// Applies the mobile control colors together so related enable, focus, and
/// selected states share a palette even in a settings-specific dialog.
class SettingsControls extends StatelessWidget {
  const SettingsControls({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = SettingsPresentation.accent(context, scheme.surface);
    return Theme(
      data: theme.copyWith(
        sliderTheme: theme.sliderTheme.copyWith(
          activeTrackColor: accent,
          inactiveTrackColor: scheme.outlineVariant,
          thumbColor: accent,
          trackHeight: 5,
          trackShape: const RoundedRectSliderTrackShape(),
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
        ),
        switchTheme: theme.switchTheme.copyWith(
          trackColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) &&
                    !states.contains(WidgetState.disabled)
                ? accent
                : null,
          ),
          thumbColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) &&
                    !states.contains(WidgetState.disabled)
                ? (accent.computeLuminance() > .179
                      ? Colors.black
                      : Colors.white)
                : null,
          ),
        ),
      ),
      child: child,
    );
  }
}

class SettingsSlider extends StatelessWidget {
  const SettingsSlider({
    super.key,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.format,
    required this.onChanged,
    this.description,
    this.step,
    this.trackDirection,
    this.divisions,
    this.onChangeEnd,
  });

  final String title;
  final String? description;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final double? step;
  final TextDirection? trackDirection;
  final String Function(double) format;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    void adjust(double delta) {
      final next = (value + delta).clamp(min, max);
      onChanged?.call(next);
      onChangeEnd?.call(next);
    }

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: AppText.body.copyWith(color: scheme.onSurface),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  format(value),
                  style: AppText.caption.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (step case final increment?) ...[
                IconButton(
                  tooltip: context.l10n.watchSeeLess,
                  onPressed: onChanged == null || value <= min
                      ? null
                      : () => adjust(-increment),
                  icon: const Icon(Icons.remove_rounded),
                ),
                IconButton(
                  tooltip: context.l10n.more,
                  onPressed: onChanged == null || value >= max
                      ? null
                      : () => adjust(increment),
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ],
          ),
          if (description case final text?) ...[
            const SizedBox(height: 4),
            Text(
              text,
              style: AppText.caption.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          Directionality(
            textDirection: trackDirection ?? Directionality.of(context),
            child: Slider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              label: format(value),
              semanticFormatterCallback: format,
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsStatusBadge extends StatelessWidget {
  const SettingsStatusBadge({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .28,
          ),
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(color: colors.onSecondaryContainer),
          ),
        ),
      ),
    );
  }
}
