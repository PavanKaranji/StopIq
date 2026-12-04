import '../driver_providers.dart';
import '../../../../core/firebase/firebase_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/widgets/app_card.dart';
import 'package:stopiq_transport/src/features/admin/domain/student_model.dart';
import 'package:stopiq_transport/src/features/driver/domain/trip_attendance_model.dart';
import 'package:stopiq_transport/src/features/driver/presentation/attendance_providers.dart';

class DriverStudentsScreen extends ConsumerStatefulWidget {
  const DriverStudentsScreen({super.key});

  @override
  ConsumerState<DriverStudentsScreen> createState() =>
      _DriverStudentsScreenState();
}

class _DriverStudentsScreenState extends ConsumerState<DriverStudentsScreen> {
  void _openDelayDialog() {
    showDialog(context: context, builder: (context) => const _DelayDialog());
  }

  @override
  Widget build(BuildContext context) {
    final studentsAsync = ref.watch(driverStudentsProvider);
    final attendanceAsync = ref.watch(tripAttendanceProvider);
    final routeAsync = ref.watch(driverRouteProvider);
    final tripId = ref.watch(activeTripIdProvider);

    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      appBar: AppBar(
        title: const Text('Trip Roster'),
        actions: [
          IconButton(
            icon: const Icon(
              Icons.warning_amber_rounded,
              color: AppColors.arrivalAlert,
            ),
            tooltip: 'Notify Delay',
            onPressed: _openDelayDialog,
          ),
        ],
      ),
      body: SafeArea(
        child: studentsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, st) => Center(child: Text('Error: $err')),
          data: (students) {
            final attendance = attendanceAsync.valueOrNull ?? {};
            final activeRoute = routeAsync.valueOrNull;
            final stops = activeRoute?.stops ?? [];

            if (students.isEmpty) {
              return Center(
                child: Text(
                  'No students assigned to this trip roster.',
                  style: AppTextStyles.body.copyWith(
                    color: AppColors.textDisabled,
                  ),
                ),
              );
            }

            // Group students by stopId
            final groupedStudents = <String, List<StudentModel>>{};
            for (var student in students) {
              groupedStudents
                  .putIfAbsent(student.defaultStopId, () => [])
                  .add(student);
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Quick delay warning bar
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s16,
                    vertical: AppSpacing.s8,
                  ),
                  child: AppCard(
                    padding: const EdgeInsets.all(AppSpacing.s12),
                    onTap: _openDelayDialog,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.notifications_active,
                          color: AppColors.arrivalAlert,
                          size: 20,
                        ),
                        const SizedBox(width: AppSpacing.s12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Running Delayed?',
                                style: AppTextStyles.bodyMedium,
                              ),
                              Text(
                                'Tap to broadcast custom delay text to parents',
                                style: AppTextStyles.caption,
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.arrow_forward_ios, size: 12),
                      ],
                    ),
                  ),
                ),

                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(AppSpacing.s16),
                    itemCount: stops.isNotEmpty ? stops.length : 1,
                    itemBuilder: (context, index) {
                      if (stops.isEmpty) {
                        return _buildStopSection(
                          stopName: 'Default Roster stops',
                          sequence: 0,
                          students: students,
                          attendanceMap: attendance,
                          tripId: tripId,
                        );
                      }

                      final stop = stops[index];
                      final stopStudents = groupedStudents[stop.stopId] ?? [];

                      if (stopStudents.isEmpty) {
                        return const SizedBox.shrink();
                      }

                      return _buildStopSection(
                        stopName: stop.name,
                        sequence: stop.sequence,
                        students: stopStudents,
                        attendanceMap: attendance,
                        tripId: tripId,
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildStopSection({
    required String stopName,
    required int sequence,
    required List<StudentModel> students,
    required Map<String, TripAttendanceRecord> attendanceMap,
    required String? tripId,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Stop Header
          Row(
            children: [
              CircleAvatar(
                radius: 12,
                backgroundColor: AppColors.emerald,
                child: Text(
                  sequence > 0 ? '$sequence' : '•',
                  style: const TextStyle(fontSize: 10, color: Colors.white),
                ),
              ),
              const SizedBox(width: AppSpacing.s12),
              Expanded(
                child: Text(
                  '$stopName (${students.length})',
                  style: AppTextStyles.h2,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s12),

          // Student list items
          ...students.map((student) {
            final record = attendanceMap[student.studentId];
            final status = record?.status ?? 'not_boarded';

            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.s8),
              child: AppCard(
                padding: const EdgeInsets.all(AppSpacing.s12),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundImage: student.photoUrl == null
                          ? null
                          : NetworkImage(student.photoUrl!),
                      child: student.photoUrl == null
                          ? const Icon(Icons.person)
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(student.name, style: AppTextStyles.bodyMedium),
                          const SizedBox(height: AppSpacing.s4),
                          Text(
                            'Parent: ${student.parentId}',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.s12),

                    // Attendance Toggle Buttons
                    Row(
                      children: [
                        _attendanceButton(
                          label: 'Boarded',
                          icon: Icons.check,
                          activeColor: AppColors.emerald,
                          isActive: status == 'boarded',
                          onTap: () => _markStudent(
                            tripId,
                            student.studentId,
                            student.name,
                            student.defaultStopId,
                            status == 'boarded' ? 'not_boarded' : 'boarded',
                          ),
                        ),
                        const SizedBox(width: AppSpacing.s8),
                        _attendanceButton(
                          label: 'Absent',
                          icon: Icons.close,
                          activeColor: AppColors.critical,
                          isActive: status == 'absent',
                          onTap: () => _markStudent(
                            tripId,
                            student.studentId,
                            student.name,
                            student.defaultStopId,
                            status == 'absent' ? 'not_boarded' : 'absent',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _attendanceButton({
    required String label,
    required IconData icon,
    required Color activeColor,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isActive ? activeColor : AppColors.bgSecondary,
          borderRadius: BorderRadius.circular(AppRadius.small),
          border: Border.all(color: isActive ? activeColor : AppColors.divider),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 14,
              color: isActive ? Colors.white : AppColors.textSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: isActive ? Colors.white : AppColors.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _markStudent(
    String? tripId,
    String id,
    String name,
    String stopId,
    String status,
  ) async {
    if (tripId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please start the route trip to mark attendance.'),
        ),
      );
      return;
    }
    try {
      await ref
          .read(tripAttendanceControllerProvider)
          .toggleIndividual(
            tripId: tripId,
            stopId: stopId,
            studentId: id,
            studentName: name,
            status: status,
            expectedStatus:
                ref.read(tripAttendanceProvider).value?[id]?.status ??
                'not_boarded',
          );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }
}

class _DelayDialog extends ConsumerStatefulWidget {
  const _DelayDialog();

  @override
  ConsumerState<_DelayDialog> createState() => _DelayDialogState();
}

class _DelayDialogState extends ConsumerState<_DelayDialog> {
  final _messageController = TextEditingController();
  int _delayMinutes = 10;
  bool _isLoading = false;

  static const List<String> _presets = [
    'Heavy Traffic congestion',
    'Minor mechanical inspection',
    'Bad weather conditions',
  ];

  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _isLoading = true);
    try {
      final tripId = ref.read(tripNotifierProvider).tripId;
      if (tripId == null) throw StateError('Start a trip first.');
      await ref.read(functionsProvider).httpsCallable('reportTripDelay').call({
        'tripId': tripId,
        'delayMinutes': _delayMinutes,
        'message': _messageController.text.trim(),
      });
      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Delay update queued.')));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.bgElevated,
      title: Text('Notify Trip Delay', style: AppTextStyles.h2),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Delay minutes selection
            Text('Estimated Delay', style: AppTextStyles.caption),
            const SizedBox(height: AppSpacing.s8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [10, 15, 20, 30].map((mins) {
                final isSelected = _delayMinutes == mins;
                return GestureDetector(
                  onTap: () => setState(() => _delayMinutes = mins),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.emerald
                          : AppColors.bgSecondary,
                      borderRadius: BorderRadius.circular(AppRadius.small),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.emerald
                            : AppColors.divider,
                      ),
                    ),
                    child: Text(
                      '$mins min',
                      style: AppTextStyles.caption.copyWith(
                        color: isSelected
                            ? Colors.white
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: AppSpacing.s20),

            // Message text field
            Text('Alert Custom Message', style: AppTextStyles.caption),
            const SizedBox(height: AppSpacing.s8),
            TextFormField(
              controller: _messageController,
              style: AppTextStyles.body,
              decoration: const InputDecoration(
                hintText: 'Enter reason (e.g. traffic signal hold)',
              ),
            ),
            const SizedBox(height: AppSpacing.s12),

            // Presets
            Text('Quick Presets', style: AppTextStyles.caption),
            const SizedBox(height: AppSpacing.s8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _presets.map((preset) {
                return GestureDetector(
                  onTap: () => setState(() => _messageController.text = preset),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.bgSecondary,
                      borderRadius: BorderRadius.circular(AppRadius.small),
                      border: Border.all(color: AppColors.divider),
                    ),
                    child: Text(
                      preset,
                      style: AppTextStyles.caption.copyWith(fontSize: 10),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.pop(context),
          child: Text(
            'Cancel',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ),
        TextButton(
          onPressed: _isLoading ? null : _send,
          child: Text(
            _isLoading ? 'Sending...' : 'Broadcast',
            style: const TextStyle(color: AppColors.emerald),
          ),
        ),
      ],
    );
  }
}
