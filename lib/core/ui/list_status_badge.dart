import 'package:flutter/material.dart';

import '../models/watch_status.dart';
import '../theme/app_text.dart';

/// The compact pastel status pill shown on My List posters.
class ListStatusBadge extends StatelessWidget {
  const ListStatusBadge({
    super.key,
    required this.status,
    this.reading = false,
  });

  final WatchStatus status;
  final bool reading;

  @override
  Widget build(BuildContext context) {
    final (fill, ink) = switch (status) {
      WatchStatus.completed => (
        const Color(0xFFCBECC4),
        const Color(0xFF0F2E14),
      ),
      WatchStatus.watching => (
        const Color(0xFFD9D2FF),
        const Color(0xFF1E1348),
      ),
      WatchStatus.planning => (
        const Color(0xFFC7E4FF),
        const Color(0xFF0C2540),
      ),
      WatchStatus.paused => (const Color(0xFFFDE3A7), const Color(0xFF3B2505)),
      WatchStatus.dropped => (const Color(0xFFFFD2D6), const Color(0xFF410E16)),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        shortLabelFor(status, reading: reading),
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: AppText.fontFamily,
          fontFamilyFallback: AppText.fontFamilyFallback,
          fontSize: 10.5,
          height: 1.1,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
          color: ink,
        ),
      ),
    );
  }
}
