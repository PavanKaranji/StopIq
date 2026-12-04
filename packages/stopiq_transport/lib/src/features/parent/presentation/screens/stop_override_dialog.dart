import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';
import 'package:stopiq_transport/src/features/parent/presentation/parent_providers.dart';

class StopOverrideDialog extends ConsumerStatefulWidget {
  const StopOverrideDialog({super.key});

  @override
  ConsumerState<StopOverrideDialog> createState() => _StopOverrideDialogState();
}

class _StopOverrideDialogState extends ConsumerState<StopOverrideDialog> {
  final _reasonController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  DateTime? _selectedDate;
  String? _selectedStopId;
  bool _isLoading = false;

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now, // Restrict to today or future only
      lastDate: now.add(const Duration(days: 30)), // Up to 30 days out
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.dark(
              primary: AppColors.emerald,
              onPrimary: Colors.white,
              surface: AppColors.bgElevated,
              onSurface: AppColors.textPrimary,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() ||
        _selectedDate == null ||
        _selectedStopId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please fill out all fields.')),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final firestore = ref.read(firestoreProvider);
      final userProfile = ref.read(userProfileProvider).value;
      final schoolId =
          userProfile?.scopePath ??
          (throw StateError('Sign in with transport claims'));
      final parentUid = userProfile?.uid ?? (throw StateError('Sign in first'));
      final parentName = userProfile?.name ?? 'Parent';

      final child = ref.read(parentSelectedChildProvider);
      if (child == null) throw StateError('Choose your child first');
      final studentId = child.studentId;
      final studentName = child.name;

      // Format date YYYY-MM-DD
      final formattedDate =
          '${_selectedDate!.year}-${_selectedDate!.month.toString().padLeft(2, '0')}-${_selectedDate!.day.toString().padLeft(2, '0')}';

      final overrideId = 'override_${DateTime.now().millisecondsSinceEpoch}';

      final record = StopOverride(
        overrideId: overrideId,
        studentId: studentId,
        studentName: studentName,
        parentId: parentUid,
        parentName: parentName,
        date: formattedDate,
        status: 'pending',
        originalStopId: child.defaultStopId,
        overrideStopId: _selectedStopId!,
        reason: _reasonController.text.trim(),
      );

      await firestore
          .doc(schoolId)
          .collection('overrides')
          .doc(overrideId)
          .set({
            ...record.toJson(),
            'tenantId': userProfile!.tenantId,
            'branchId': userProfile.branchId,
          });

      if (mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Stop override request submitted to Admin for approval.',
              style: AppTextStyles.body.copyWith(color: Colors.white),
            ),
            backgroundColor: AppColors.emerald,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to submit override: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeRoute = ref.watch(parentRouteProvider).value;
    final stops = activeRoute?.stops ?? [];

    return AlertDialog(
      backgroundColor: AppColors.bgElevated,
      title: Text('Request Stop Override', style: AppTextStyles.h2),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Student descriptor
              Text('Student Profile', style: AppTextStyles.caption),
              const SizedBox(height: AppSpacing.s4),
              Text(
                ref.watch(parentSelectedChildProvider)?.name ??
                    'No child selected',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.s16),

              // Date Picker Button
              Text('Target Date', style: AppTextStyles.caption),
              const SizedBox(height: AppSpacing.s8),
              InkWell(
                onTap: _selectDate,
                borderRadius: BorderRadius.circular(AppRadius.small),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.bgSecondary,
                    borderRadius: BorderRadius.circular(AppRadius.small),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _selectedDate == null
                            ? 'Select override date'
                            : '${_selectedDate!.day}/${_selectedDate!.month}/${_selectedDate!.year}',
                        style: AppTextStyles.body.copyWith(
                          color: _selectedDate == null
                              ? AppColors.textMuted
                              : AppColors.textPrimary,
                        ),
                      ),
                      Icon(
                        Icons.calendar_month,
                        size: 18,
                        color: AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.s16),

              // Dropdown Stop selector
              Text('Override Stop', style: AppTextStyles.caption),
              const SizedBox(height: AppSpacing.s8),
              DropdownButtonFormField<String>(
                initialValue: _selectedStopId,
                dropdownColor: AppColors.bgElevated,
                decoration: const InputDecoration(
                  hintText: 'Select temporary stop',
                ),
                items: stops.map((stop) {
                  return DropdownMenuItem<String>(
                    value: stop.stopId,
                    child: Text(stop.name, style: AppTextStyles.body),
                  );
                }).toList(),
                onChanged: (val) => setState(() => _selectedStopId = val),
                validator: (val) => val == null ? 'Please select a stop' : null,
              ),
              const SizedBox(height: AppSpacing.s16),

              // Reason
              Text('Reason for Override', style: AppTextStyles.caption),
              const SizedBox(height: AppSpacing.s8),
              TextFormField(
                controller: _reasonController,
                style: AppTextStyles.body,
                decoration: const InputDecoration(
                  hintText: 'Enter reason (e.g. going to grandparent house)',
                ),
                validator: (val) => (val == null || val.trim().isEmpty)
                    ? 'Please enter a reason'
                    : null,
              ),
            ],
          ),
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
          onPressed: _isLoading ? null : _submit,
          child: Text(
            _isLoading ? 'Submitting...' : 'Submit Request',
            style: const TextStyle(color: AppColors.emerald),
          ),
        ),
      ],
    );
  }
}
