import 'package:material_ui/material_ui.dart';

import '../core/server_latency_tester.dart';
import 'ltr_text.dart';

/// Compact, strictly LTR badge displaying real TCP latency measurement state
/// for a server profile.
class LatencyBadge extends StatelessWidget {
  const LatencyBadge({super.key, required this.result});

  final ServerLatencyResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    switch (result.status) {
      case ServerLatencyStatus.untested:
        return const SizedBox.shrink();

      case ServerLatencyStatus.testing:
        return SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: colorScheme.primary,
          ),
        );

      case ServerLatencyStatus.reachable:
        final ms = result.latencyMs;
        if (ms == null) {
          return _BadgeChip(
            label: '--',
            backgroundColor: Colors.transparent,
            foregroundColor: colorScheme.onSurfaceVariant.withValues(
              alpha: 0.65,
            ),
          );
        }
        final Color accent;
        if (ms <= 150) {
          accent = const Color(0xFF22C55E);
        } else if (ms <= 350) {
          accent = const Color(0xFFF59E0B);
        } else {
          accent = colorScheme.error;
        }
        return _BadgeChip(
          label: '$ms ms',
          backgroundColor: accent.withValues(alpha: 0.14),
          foregroundColor: accent,
        );

      case ServerLatencyStatus.unreachable:
        return _BadgeChip(
          label: '--',
          backgroundColor: Colors.transparent,
          foregroundColor: colorScheme.onSurfaceVariant.withValues(alpha: 0.65),
        );

      case ServerLatencyStatus.notApplicable:
        return _BadgeChip(
          label: 'N/A',
          backgroundColor: colorScheme.surfaceContainerHighest,
          foregroundColor: colorScheme.onSurfaceVariant,
        );
    }
  }
}

class _BadgeChip extends StatelessWidget {
  const _BadgeChip({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: LtrText(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: foregroundColor,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
