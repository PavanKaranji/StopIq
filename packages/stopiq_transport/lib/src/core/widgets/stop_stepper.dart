import 'package:flutter/material.dart';

import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/widgets/status_pill.dart';

/// The lifecycle state of a stop on a route.
enum StopStatus {
  /// The bus has already departed from this stop.
  completed,

  /// The bus is currently heading toward this stop.
  current,

  /// The bus has not yet reached this stop.
  upcoming,
}

/// Data model for a single entry in the [StopStepper].
class StopStepperItem {
  const StopStepperItem({
    required this.time,
    required this.name,
    required this.studentCount,
    required this.status,
    this.sequenceNumber,
  });

  /// Scheduled or actual arrival time (e.g. "7:45 AM").
  final String time;

  /// Stop name (e.g. "Oak Avenue & 3rd").
  final String name;

  /// Number of students at this stop.
  final int studentCount;

  /// Current lifecycle state.
  final StopStatus status;

  /// Position in the route sequence. Shown inside the dot for upcoming stops.
  final int? sequenceNumber;
}

/// A vertical stepper that visualizes a sequence of bus stops.
///
/// Each stop is rendered with a time column, a connector column with a status
/// dot, and a details column. The current stop is visually highlighted.
class StopStepper extends StatelessWidget {
  const StopStepper({super.key, required this.stops, this.onStopTap});

  /// Ordered list of stops to display.
  final List<StopStepperItem> stops;

  /// Callback when a stop item is tapped.
  final void Function(int index)? onStopTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(stops.length, (index) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onStopTap != null ? () => onStopTap!(index) : null,
          child: _StopRow(
            item: stops[index],
            isFirst: index == 0,
            isLast: index == stops.length - 1,
            previousCompleted:
                index > 0 && stops[index - 1].status == StopStatus.completed,
          ),
        );
      }),
    );
  }
}

// ── Private row widget ─────────────────────────────────────────────────────

class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.item,
    required this.isFirst,
    required this.isLast,
    required this.previousCompleted,
  });

  final StopStepperItem item;
  final bool isFirst;
  final bool isLast;
  final bool previousCompleted;

  @override
  Widget build(BuildContext context) {
    final isCurrent = item.status == StopStatus.current;

    Widget row = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Time column ──────────────────────────────────────────────
            SizedBox(
              width: 60,
              child: Align(
                alignment: Alignment.topLeft,
                child: Text(
                  item.time,
                  style: AppTextStyles.caption.copyWith(
                    color: isCurrent
                        ? AppColors.arrivalAlert
                        : AppColors.textMuted,
                  ),
                ),
              ),
            ),

            // ── Connector column ─────────────────────────────────────────
            SizedBox(
              width: 40,
              child: Column(
                children: [
                  // Top connector
                  if (!isFirst)
                    Expanded(
                      child: Center(
                        child: Container(
                          width: 2,
                          color: previousCompleted
                              ? AppColors.emerald
                              : AppColors.divider,
                        ),
                      ),
                    )
                  else
                    const Expanded(child: SizedBox.shrink()),

                  // Status dot
                  _buildDot(),

                  // Bottom connector
                  if (!isLast)
                    Expanded(
                      child: Center(
                        child: Container(
                          width: 2,
                          color: item.status == StopStatus.completed
                              ? AppColors.emerald
                              : AppColors.divider,
                        ),
                      ),
                    )
                  else
                    const Expanded(child: SizedBox.shrink()),
                ],
              ),
            ),

            // ── Details column ───────────────────────────────────────────
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: isCurrent
                        ? AppTextStyles.bodyMedium
                        : AppTextStyles.body.copyWith(
                            color: item.status == StopStatus.completed
                                ? AppColors.textSecondary
                                : null,
                          ),
                  ),
                  Text(
                    '${item.studentCount} students',
                    style: AppTextStyles.caption,
                  ),
                  if (isCurrent)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.s4),
                      child: StatusPill(
                        label: 'NEXT STOP',
                        color: AppColors.arrivalAlert,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    // Highlight current stop row
    if (isCurrent) {
      row = Container(
        decoration: BoxDecoration(
          color: AppColors.arrivalAlert.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(AppRadius.small),
        ),
        padding: const EdgeInsets.all(AppSpacing.s8),
        child: row,
      );
    }

    return row;
  }

  // ── Dot variants ─────────────────────────────────────────────────────────

  Widget _buildDot() {
    switch (item.status) {
      case StopStatus.completed:
        return Container(
          width: 20,
          height: 20,
          decoration: const BoxDecoration(
            color: AppColors.emerald,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.check, size: 12, color: Colors.white),
        );

      case StopStatus.current:
        return Container(
          width: 24,
          height: 24,
          decoration: const BoxDecoration(
            color: AppColors.arrivalAlert,
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.navigation, size: 14, color: Colors.white),
        );

      case StopStatus.upcoming:
        return Container(
          width: 20,
          height: 20,
          decoration: BoxDecoration(
            color: AppColors.bgElevated,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.divider),
          ),
          child: Center(
            child: Text(
              '${item.sequenceNumber ?? ''}',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textDisabled,
                fontSize: 10,
              ),
            ),
          ),
        );
    }
  }
}
