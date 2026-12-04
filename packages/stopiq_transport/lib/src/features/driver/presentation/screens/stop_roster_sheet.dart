import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/widgets/app_button.dart';
import 'package:stopiq_transport/src/core/widgets/app_card.dart';
import 'package:stopiq_transport/src/core/widgets/status_pill.dart';
import 'package:stopiq_transport/src/features/admin/domain/route_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/student_model.dart';
import 'package:stopiq_transport/src/features/driver/domain/trip_attendance_model.dart';
import 'package:stopiq_transport/src/features/driver/presentation/attendance_providers.dart';

class StopRosterSheet extends ConsumerWidget {
  final RouteStop stop;
  final String tripId;
  final String tripType;

  const StopRosterSheet({
    super.key,
    required this.stop,
    required this.tripId,
    required this.tripType,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final studentsAsync = ref.watch(driverStudentsProvider);
    final attendanceAsync = ref.watch(tripAttendanceProvider);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.s16),
      decoration: BoxDecoration(
        color: AppColors.bgPrimary,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.dialog),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: AppColors.divider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(stop.name, style: AppTextStyles.h2),
                  const SizedBox(height: 4),
                  Text(
                    'Scheduled: ${stop.scheduledTime} · Step #${stop.sequence}',
                    style: AppTextStyles.caption,
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s20),

          // Stop Students & Bulk Actions
          studentsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, st) => Text('Error: $err'),
            data: (allStudents) {
              // Filter students assigned to this stop
              final stopStudents = allStudents
                  .where((s) => s.defaultStopId == stop.stopId)
                  .toList();

              if (stopStudents.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: Text(
                      'No students assigned to this stop.',
                      style: AppTextStyles.body.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                );
              }

              final attendanceMap = attendanceAsync.value ?? {};

              return Column(
                children: [
                  // Bulk Action Button
                  _buildBulkButton(context, ref, stopStudents, attendanceMap),
                  const SizedBox(height: AppSpacing.s16),

                  // Student Roster List
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.4,
                    ),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: stopStudents.length,
                      itemBuilder: (context, index) {
                        final student = stopStudents[index];
                        final record = attendanceMap[student.studentId];
                        final status = record?.status ?? 'not_boarded';

                        return Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.s8),
                          child: AppCard(
                            padding: const EdgeInsets.all(AppSpacing.s12),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  foregroundImage: student.photoUrl == null
                                      ? null
                                      : NetworkImage(student.photoUrl!),
                                  radius: 18,
                                  backgroundColor: AppColors.bgElevated,
                                  child: Text(
                                    student.name.isNotEmpty
                                        ? student.name[0].toUpperCase()
                                        : 'S',
                                    style: AppTextStyles.bodyMedium,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.s12),
                                Expanded(
                                  child: Text(
                                    student.name,
                                    style: AppTextStyles.bodyMedium,
                                  ),
                                ),
                                _buildStatusToggle(
                                  context,
                                  ref,
                                  student,
                                  status,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildBulkButton(
    BuildContext context,
    WidgetRef ref,
    List<StudentModel> students,
    Map<String, TripAttendanceRecord> attendanceMap,
  ) {
    final controller = ref.read(tripAttendanceControllerProvider);
    final isPickup = tripType == 'pickup';

    if (isPickup) {
      // Find students not yet boarded/absent
      final pendingCount = students.where((s) {
        final stat = attendanceMap[s.studentId]?.status ?? 'not_boarded';
        return stat == 'not_boarded';
      }).length;

      return AppButton(
        label: 'Mark All Boarded ($pendingCount)',
        isFullWidth: true,
        variant: AppButtonVariant.primary,
        onPressed: pendingCount == 0
            ? null
            : () async {
                try {
                  await controller.boardAllAtStop(
                    tripId: tripId,
                    stopId: stop.stopId,
                    students: students
                        .where(
                          (s) =>
                              (attendanceMap[s.studentId]?.status ??
                                  'not_boarded') ==
                              (isPickup ? 'not_boarded' : 'boarded'),
                        )
                        .toList(),
                  );
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('$e')));
                  }
                  return;
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Marked all ${students.length} students as Boarded.',
                      ),
                      backgroundColor: AppColors.emerald,
                    ),
                  );
                }
              },
      );
    } else {
      // Drop trip
      final pendingCount = students.where((s) {
        final stat = attendanceMap[s.studentId]?.status ?? 'not_boarded';
        return stat != 'deboarded';
      }).length;

      return AppButton(
        label: 'Mark All Deboarded ($pendingCount)',
        isFullWidth: true,
        variant: AppButtonVariant.primary,
        onPressed: pendingCount == 0
            ? null
            : () async {
                try {
                  await controller.deboardAllAtStop(
                    tripId: tripId,
                    stopId: stop.stopId,
                    students: students
                        .where(
                          (s) =>
                              (attendanceMap[s.studentId]?.status ??
                                  'not_boarded') ==
                              (isPickup ? 'not_boarded' : 'boarded'),
                        )
                        .toList(),
                  );
                } catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text('$e')));
                  }
                  return;
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Marked all ${students.length} students as Deboarded.',
                      ),
                      backgroundColor: AppColors.emerald,
                    ),
                  );
                }
              },
      );
    }
  }

  Widget _buildStatusToggle(
    BuildContext context,
    WidgetRef ref,
    StudentModel student,
    String status,
  ) {
    final controller = ref.read(tripAttendanceControllerProvider);

    Color pillColor;
    String label;
    switch (status) {
      case 'boarded':
        pillColor = AppColors.emerald;
        label = 'Boarded';
        break;
      case 'absent':
        pillColor = AppColors.critical;
        label = 'Absent';
        break;
      case 'deboarded':
        pillColor = AppColors.info;
        label = 'Dropped';
        break;
      case 'not_boarded':
      default:
        pillColor = AppColors.textDisabled;
        label = 'Not Boarded';
    }

    return GestureDetector(
      onTap: () async {
        // Cycle status: not_boarded -> boarded -> absent -> not_boarded
        // For drop trips: not_boarded -> boarded -> deboarded -> absent -> not_boarded
        String nextStatus;
        if (tripType == 'pickup') {
          if (status == 'not_boarded') {
            nextStatus = 'boarded';
          } else if (status == 'boarded') {
            nextStatus = 'absent';
          } else {
            nextStatus = 'not_boarded';
          }
        } else {
          if (status == 'not_boarded') {
            nextStatus = 'boarded';
          } else if (status == 'boarded') {
            nextStatus = 'deboarded';
          } else if (status == 'deboarded') {
            nextStatus = 'absent';
          } else {
            nextStatus = 'not_boarded';
          }
        }

        try {
          await controller.toggleIndividual(
            tripId: tripId,
            stopId: stop.stopId,
            studentId: student.studentId,
            studentName: student.name,
            status: nextStatus,
            expectedStatus: status,
          );
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text('$e')));
          }
        }
      },
      child: StatusPill(label: label, color: pillColor),
    );
  }
}
