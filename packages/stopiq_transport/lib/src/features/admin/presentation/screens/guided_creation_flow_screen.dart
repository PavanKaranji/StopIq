import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../../../maps/transport_map.dart';
import 'package:stopiq_transport/src/core/firebase/firebase_providers.dart';

import 'dart:async';
import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/widgets/app_button.dart';
import 'package:stopiq_transport/src/core/widgets/app_card.dart';
import 'package:stopiq_transport/src/core/widgets/status_pill.dart';
import 'package:stopiq_transport/src/features/admin/domain/bus_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/driver_invite_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/parent_invite_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/route_model.dart';
import 'package:stopiq_transport/src/features/admin/domain/student_model.dart';
import 'package:stopiq_transport/src/features/admin/presentation/admin_providers.dart';
import 'package:stopiq_transport/src/features/admin/presentation/guided_flow_providers.dart';

class CsvStudentRow {
  final String studentName;
  final String parentName;
  final String parentPhone;
  final String parentEmail;
  final String stopName;
  String? matchedStopId;

  CsvStudentRow({
    required this.studentName,
    required this.parentName,
    required this.parentPhone,
    required this.parentEmail,
    required this.stopName,
    this.matchedStopId,
  });
}

class GuidedCreationFlowScreen extends ConsumerStatefulWidget {
  const GuidedCreationFlowScreen({super.key});

  @override
  ConsumerState<GuidedCreationFlowScreen> createState() =>
      _GuidedCreationFlowScreenState();
}

class _GuidedCreationFlowScreenState
    extends ConsumerState<GuidedCreationFlowScreen> {
  final _busFormKey = GlobalKey<FormState>();
  final _routeFormKey = GlobalKey<FormState>();

  // Step 1 Controllers
  final _plateController = TextEditingController();
  final _capacityController = TextEditingController();
  String _busStatus = 'active';

  // Step 2 Controllers
  final _routeNameController = TextEditingController();
  final List<RouteStop> _stops = [];

  // Step 3 Variables
  String? _selectedBusId;
  String? _selectedDriverId;
  final _driverInviteEmailController = TextEditingController();
  final _driverInvitePhoneController = TextEditingController();
  bool _isSendingDriverInvite = false;

  // Step 4 Variables
  List<CsvStudentRow> _parsedStudents = [];
  bool _isImporting = false;
  final _csvController = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadExistingRouteData();
    });
  }

  void _loadExistingRouteData() {
    final routeId = ref.read(guidedFlowRouteIdProvider);
    if (routeId == null) return;

    final routes = ref.read(adminRoutesStreamProvider).value ?? [];
    final routeIndex = routes.indexWhere((r) => r.routeId == routeId);
    if (routeIndex == -1) return;

    final route = routes[routeIndex];
    setState(() {
      _routeNameController.text = route.name;
      _stops.addAll(route.stops);
      _selectedBusId = route.busId;
      _selectedDriverId = route.driverId;
      if (route.busId != null) {
        ref.read(guidedFlowBusIdProvider.notifier).state = route.busId;
        final buses = ref.read(adminBusesStreamProvider).value ?? [];
        final bus = buses.firstWhere(
          (b) => b.busId == route.busId,
          orElse: () => BusModel(busId: '', schoolId: '', plateNumber: ''),
        );
        if (bus.busId.isNotEmpty) {
          _plateController.text = bus.plateNumber;
          _capacityController.text = '${bus.capacity}';
          _busStatus = bus.status;
        }
      }

      final resumeStep = ref.read(guidedFlowResumeStepProvider);
      ref.read(guidedFlowCurrentStepProvider.notifier).state = resumeStep;
    });
  }

  @override
  void dispose() {
    _plateController.dispose();
    _capacityController.dispose();
    _routeNameController.dispose();
    _driverInviteEmailController.dispose();
    _driverInvitePhoneController.dispose();
    _csvController.dispose();
    super.dispose();
  }

  bool _isAdvancing = false;
  Future<void> _handleNext() async {
    if (_isAdvancing) return;
    setState(() => _isAdvancing = true);
    try {
      await _advance();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Setup failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _isAdvancing = false);
    }
  }

  Future<void> _advance() async {
    final currentStep = ref.read(guidedFlowCurrentStepProvider);
    final repo = ref.read(adminRepositoryProvider);
    final routeId =
        ref.read(guidedFlowRouteIdProvider) ??
        'route_${DateTime.now().millisecondsSinceEpoch}';

    if (currentStep == 0) {
      if (!_busFormKey.currentState!.validate()) return;
      final busId =
          ref.read(guidedFlowBusIdProvider) ??
          'bus_${DateTime.now().millisecondsSinceEpoch}';

      final bus = BusModel(
        busId: busId,
        schoolId: '', // populated by repo
        plateNumber: _plateController.text.trim(),
        capacity: int.parse(_capacityController.text),
        status: _busStatus,
        routeId: routeId,
      );

      ref.read(guidedFlowRouteIdProvider.notifier).state = routeId;
      ref.read(guidedFlowBusIdProvider.notifier).state = busId;
      await repo.prepareRouteBus(
        bus,
        RouteModel(
          routeId: routeId,
          schoolId: '',
          name: _routeNameController.text.isEmpty
              ? 'New Route'
              : _routeNameController.text,
          polyline: const [],
          stops: const [],
          routeSetupStatus: 'bus_added',
          busId: busId,
        ),
      );
      if (!mounted) return;
      setState(() => _selectedBusId = busId);

      ref.read(guidedFlowCurrentStepProvider.notifier).state = 1;
    } else if (currentStep == 1) {
      if (!_routeFormKey.currentState!.validate()) return;
      if (_stops.isEmpty) {
        if (!mounted) return;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please add at least one stop to the route.'),
          ),
        );
        return;
      }

      final routes = ref.read(adminRoutesStreamProvider).value ?? [];
      final existingRoute = routes.firstWhere((r) => r.routeId == routeId);

      final updatedRoute = existingRoute.copyWith(
        name: _routeNameController.text.trim(),
        stops: _stops,
        routeSetupStatus: 'stops_added',
      );

      await repo.saveRoute(updatedRoute);
      ref.read(guidedFlowCurrentStepProvider.notifier).state = 2;
    } else if (currentStep == 2) {
      if (_selectedBusId == null) {
        if (!mounted) return;
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Please select a bus.')));
        return;
      }

      await repo.linkBusAndDriverToRoute(
        routeId,
        _selectedBusId!,
        _selectedDriverId,
      );
      ref.read(guidedFlowCurrentStepProvider.notifier).state = 3;
    } else if (currentStep == 3) {
      // Final activation
      try {
        await repo.activateRoute(routeId);
        if (!mounted) return;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Route successfully activated!'),
            backgroundColor: AppColors.emerald,
          ),
        );
        context.pop();
      } catch (e) {
        if (!mounted) return;
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Verification Failed: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentStep = ref.watch(guidedFlowCurrentStepProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          ref.read(guidedFlowRouteIdProvider) == null
              ? 'Set Up Route'
              : 'Edit Setup Wizard',
          style: AppTextStyles.h2,
        ),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.pop(),
        ),
      ),
      body: Column(
        children: [
          _buildStepper(currentStep),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.s16),
              child: _buildStepBody(currentStep),
            ),
          ),
          _buildBottomNav(currentStep),
        ],
      ),
    );
  }

  Widget _buildStepper(int activeStep) {
    final steps = ['Add Bus', 'Create Route', 'Link Operator', 'Assign Roster'];

    return Container(
      padding: const EdgeInsets.symmetric(
        vertical: AppSpacing.s16,
        horizontal: AppSpacing.s8,
      ),
      color: AppColors.bgSecondary,
      child: Row(
        children: List.generate(steps.length * 2 - 1, (index) {
          if (index.isOdd) {
            final lineIndex = index ~/ 2;
            final isCompleted = lineIndex < activeStep;
            return Expanded(
              child: Container(
                height: 2,
                color: isCompleted ? AppColors.emerald : AppColors.divider,
              ),
            );
          }

          final stepIndex = index ~/ 2;
          final isCurrent = stepIndex == activeStep;
          final isCompleted = stepIndex < activeStep;

          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: isCompleted
                      ? AppColors.emerald
                      : (isCurrent
                            ? AppColors.emerald.withValues(alpha: 0.2)
                            : AppColors.divider),
                  child: isCompleted
                      ? const Icon(Icons.check, size: 16, color: Colors.white)
                      : Text(
                          '${stepIndex + 1}',
                          style: AppTextStyles.caption.copyWith(
                            color: isCurrent
                                ? AppColors.emerald
                                : AppColors.textDisabled,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
                const SizedBox(height: 4),
                Text(
                  steps[stepIndex],
                  style: AppTextStyles.caption.copyWith(
                    fontSize: 10,
                    color: isCurrent
                        ? AppColors.textPrimary
                        : (isCompleted
                              ? AppColors.textSecondary
                              : AppColors.textDisabled),
                    fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildStepBody(int step) {
    switch (step) {
      case 0:
        return _buildStep1Bus();
      case 1:
        return _buildStep2Route();
      case 2:
        return _buildStep3Link();
      case 3:
        return _buildStep4Students();
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildStep1Bus() {
    return Form(
      key: _busFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Enter Bus Details', style: AppTextStyles.cardTitle),
          const SizedBox(height: AppSpacing.s16),
          TextFormField(
            controller: _plateController,
            decoration: const InputDecoration(
              labelText: 'Plate Number',
              hintText: 'e.g. KA-01-AB-1234',
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: AppSpacing.s16),
          TextFormField(
            controller: _capacityController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Capacity (Seats)',
              hintText: 'e.g. 50',
            ),
            validator: (v) => (v == null || int.tryParse(v) == null)
                ? 'Enter a valid number'
                : null,
          ),
          const SizedBox(height: AppSpacing.s20),
          Text('Bus Operational Status', style: AppTextStyles.bodyMedium),
          const SizedBox(height: AppSpacing.s8),
          Row(
            children: [
              ChoiceChip(
                label: const Text('Active'),
                selected: _busStatus == 'active',
                selectedColor: AppColors.emerald.withValues(alpha: 0.2),
                checkmarkColor: AppColors.emerald,
                onSelected: (selected) {
                  if (selected) setState(() => _busStatus = 'active');
                },
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Maintenance'),
                selected: _busStatus == 'maintenance',
                selectedColor: AppColors.critical.withValues(alpha: 0.2),
                checkmarkColor: AppColors.critical,
                onSelected: (selected) {
                  if (selected) setState(() => _busStatus = 'maintenance');
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStep2Route() {
    return Form(
      key: _routeFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Route Information', style: AppTextStyles.cardTitle),
          const SizedBox(height: AppSpacing.s16),
          TextFormField(
            controller: _routeNameController,
            decoration: const InputDecoration(
              labelText: 'Route Name',
              hintText: 'e.g. Route A - North Bengaluru',
            ),
            validator: (v) =>
                (v == null || v.trim().isEmpty) ? 'Required' : null,
          ),
          const SizedBox(height: AppSpacing.s24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Interactive Route Stops Map',
                style: AppTextStyles.bodyMedium,
              ),
              Text(
                'Long-press map to drop a stop pin',
                style: AppTextStyles.caption.copyWith(color: AppColors.emerald),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s8),
          _buildMapPickerCanvas(),
          const SizedBox(height: AppSpacing.s20),
          Text('Stop Roster Sequence', style: AppTextStyles.bodyMedium),
          const SizedBox(height: AppSpacing.s8),
          if (_stops.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  'No stops added. Long-press the map above to add stops.',
                  style: AppTextStyles.caption,
                ),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _stops.length,
              itemBuilder: (context, index) {
                final stop = _stops[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8.0),
                  child: AppCard(
                    child: ListTile(
                      leading: CircleAvatar(
                        radius: 12,
                        backgroundColor: AppColors.emerald,
                        child: Text(
                          '${stop.sequence}',
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      title: Text(stop.name, style: AppTextStyles.bodyMedium),
                      subtitle: Text(
                        'Scheduled Arrival: ${stop.scheduledTime}',
                      ),
                      trailing: IconButton(
                        icon: const Icon(
                          Icons.delete_outline,
                          color: AppColors.critical,
                        ),
                        onPressed: () {
                          setState(() {
                            _stops.removeAt(index);
                            // Re-sequence
                            for (int i = 0; i < _stops.length; i++) {
                              _stops[i] = RouteStop(
                                stopId: _stops[i].stopId,
                                name: _stops[i].name,
                                lat: _stops[i].lat,
                                lng: _stops[i].lng,
                                sequence: i + 1,
                                scheduledTime: _stops[i].scheduledTime,
                              );
                            }
                          });
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildMapPickerCanvas() => SizedBox(
    height: 280,
    child: TransportMap(stops: _stops, onLongPress: _showAddStopDialog),
  );

  void _showAddStopDialog(LatLng location) {
    final stopNameController = TextEditingController();
    final timeController = TextEditingController(text: '08:00');

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Add Stop Details'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: stopNameController,
                decoration: const InputDecoration(labelText: 'Stop Name'),
                autofocus: true,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: timeController,
                decoration: const InputDecoration(
                  labelText: 'Scheduled Arrival Time (HH:mm)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (stopNameController.text.trim().isEmpty) return;

                // Use the exact coordinates confirmed on the map.
                final double lat = location.latitude;
                final double lng = location.longitude;

                setState(() {
                  _stops.add(
                    RouteStop(
                      stopId: 'stop_${DateTime.now().millisecondsSinceEpoch}',
                      name: stopNameController.text.trim(),
                      lat: lat,
                      lng: lng,
                      sequence: _stops.length + 1,
                      scheduledTime: timeController.text.trim(),
                    ),
                  );
                });
                Navigator.of(context).pop();
              },
              child: const Text('Add Stop'),
            ),
          ],
        );
      },
    );
  }

  Widget _buildStep3Link() {
    final busesAsync = ref.watch(adminBusesStreamProvider);
    final driversAsync = ref.watch(adminDriversStreamProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Link Bus & Driver to Route', style: AppTextStyles.cardTitle),
        const SizedBox(height: AppSpacing.s16),

        // Bus Selector
        busesAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, st) => Text('Error loading buses: $err'),
          data: (buses) {
            return DropdownButtonFormField<String>(
              initialValue: _selectedBusId,
              decoration: const InputDecoration(
                labelText: 'Select Assigned Bus',
              ),
              items: buses.map((bus) {
                return DropdownMenuItem(
                  value: bus.busId,
                  child: Text('${bus.plateNumber} (Capacity: 50)'),
                );
              }).toList(),
              onChanged: (val) => setState(() => _selectedBusId = val),
            );
          },
        ),
        const SizedBox(height: AppSpacing.s20),

        // Driver Selector
        driversAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (err, st) => Text('Error loading drivers: $err'),
          data: (drivers) {
            return DropdownButtonFormField<String>(
              initialValue: _selectedDriverId,
              decoration: const InputDecoration(
                labelText: 'Assign Driver (Optional)',
                helperText:
                    'Select an existing operator or invite a new one below',
              ),
              items: [
                const DropdownMenuItem(
                  value: null,
                  child: Text('Keep Unassigned'),
                ),
                ...drivers.map((drv) {
                  return DropdownMenuItem(
                    value: drv.uid,
                    child: Text(drv.name),
                  );
                }),
              ],
              onChanged: (val) => setState(() => _selectedDriverId = val),
            );
          },
        ),
        const SizedBox(height: AppSpacing.s32),

        // Invite Operator
        Text('Invite New Operator', style: AppTextStyles.bodyMedium),
        const SizedBox(height: AppSpacing.s8),
        AppCard(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: Column(
            children: [
              TextField(
                controller: _driverInviteEmailController,
                decoration: const InputDecoration(
                  labelText: 'Driver Email Address',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _driverInvitePhoneController,
                decoration: const InputDecoration(
                  labelText: 'Driver Phone Number (Optional)',
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: _isSendingDriverInvite
                    ? const CircularProgressIndicator()
                    : AppButton(
                        label: 'Send Operator Invite',
                        onPressed: _sendDriverInvite,
                        variant: AppButtonVariant.primary,
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _sendDriverInvite() async {
    final email = _driverInviteEmailController.text.trim();
    final phone = _driverInvitePhoneController.text.trim();
    if (email.isEmpty && phone.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter an email or phone number.')),
      );
      return;
    }

    setState(() => _isSendingDriverInvite = true);

    try {
      final repo = ref.read(adminRepositoryProvider);
      final invite = DriverInvite(
        inviteId: 'invite_${DateTime.now().millisecondsSinceEpoch}',
        schoolId: '',
        phone: phone.isEmpty ? null : phone,
        email: email.isEmpty ? null : email,
        createdBy: ref.read(userProfileProvider).value!.uid,
        createdAt: DateTime.now(),
      );

      await repo.createDriverInvite(invite);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invitation saved. Delivery is not connected yet.'),
          backgroundColor: AppColors.emerald,
        ),
      );
      _driverInviteEmailController.clear();
      _driverInvitePhoneController.clear();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to send invite: $e')));
    } finally {
      setState(() => _isSendingDriverInvite = false);
    }
  }

  Widget _buildStep4Students() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Assign Students to Stops', style: AppTextStyles.cardTitle),
        const SizedBox(height: AppSpacing.s12),
        Text(
          'Upload route roster via CSV to automatically link students to bus stops, or add manually in database.',
          style: AppTextStyles.caption,
        ),
        const SizedBox(height: AppSpacing.s20),

        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Bulk CSV Import via Copy-Paste',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: 4),
              Text(
                'Header row must match exactly: studentName, parentName, parentPhone, parentEmail, stopName',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _csvController,
                maxLines: 6,
                keyboardType: TextInputType.multiline,
                style: AppTextStyles.body,
                decoration: InputDecoration(
                  hintText:
                      'studentName, parentName, parentPhone, parentEmail, stopName\nJohn Doe, Jane Doe, +919999999999, jane@example.com, Green Park Stop\n...',
                  hintStyle: AppTextStyles.caption.copyWith(
                    color: AppColors.textDisabled,
                  ),
                  filled: true,
                  fillColor: AppColors.bgSecondary,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: _isImporting
                    ? const CircularProgressIndicator()
                    : AppButton(
                        label: 'Parse & Preview CSV Roster',
                        onPressed: () => _parseCsvText(_csvController.text),
                        variant: AppButtonVariant.primary,
                      ),
              ),
            ],
          ),
        ),

        if (_parsedStudents.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.s24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Import Roster Preview', style: AppTextStyles.bodyMedium),
              StatusPill(
                label: '${_parsedStudents.length} Students Parsed',
                color: AppColors.emerald,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s8),
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _parsedStudents.length.clamp(0, 10),
            itemBuilder: (context, index) {
              final student = _parsedStudents[index];
              final hasMatch = student.matchedStopId != null;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: AppCard(
                  child: ListTile(
                    title: Text(
                      student.studentName,
                      style: AppTextStyles.bodyMedium,
                    ),
                    subtitle: Text('Stop: ${student.stopName}'),
                    trailing: Icon(
                      hasMatch
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      color: hasMatch ? AppColors.emerald : AppColors.critical,
                    ),
                  ),
                ),
              );
            },
          ),
          if (_parsedStudents.length > 10)
            Padding(
              padding: const EdgeInsets.all(8.0),
              child: Center(
                child: Text(
                  'And ${_parsedStudents.length - 10} more...',
                  style: AppTextStyles.caption,
                ),
              ),
            ),
        ],
      ],
    );
  }

  Future<void> _parseCsvText(String csvText) async {
    if (csvText.trim().isEmpty) return;
    setState(() => _isImporting = true);
    try {
      final List<List<dynamic>> rows = csv.decode(csvText);

      if (rows.length <= 1) {
        throw Exception('CSV text is empty or missing data rows');
      }

      // Check header format
      final headers = rows.first
          .map((e) => e.toString().trim().toLowerCase())
          .toList();
      final nameIdx = headers.indexOf('studentname');
      final parentNameIdx = headers.indexOf('parentname');
      final parentPhoneIdx = headers.indexOf('parentphone');
      final parentEmailIdx = headers.indexOf('parentemail');
      final stopNameIdx = headers.indexOf('stopname');

      if (nameIdx == -1 || stopNameIdx == -1) {
        throw Exception(
          'Invalid CSV template. Must contain studentName and stopName columns.',
        );
      }

      final studentsList = <CsvStudentRow>[];
      for (int i = 1; i < rows.length; i++) {
        final row = rows[i];
        if (row.length <= nameIdx || row.length <= stopNameIdx) continue;

        final name = row[nameIdx].toString().trim();
        final stopName = row[stopNameIdx].toString().trim();
        if (name.isEmpty || stopName.isEmpty) continue;

        final pName = parentNameIdx != -1 && row.length > parentNameIdx
            ? row[parentNameIdx].toString().trim()
            : 'Parent';
        final pPhone = parentPhoneIdx != -1 && row.length > parentPhoneIdx
            ? row[parentPhoneIdx].toString().trim()
            : '';
        final pEmail = parentEmailIdx != -1 && row.length > parentEmailIdx
            ? row[parentEmailIdx].toString().trim()
            : '';

        // Match stopName
        final matchedStop = _stops.firstWhere(
          (s) => s.name.toLowerCase() == stopName.toLowerCase(),
          orElse: () => const RouteStop(
            stopId: '',
            name: '',
            lat: 0,
            lng: 0,
            sequence: 0,
            scheduledTime: '',
          ),
        );

        studentsList.add(
          CsvStudentRow(
            studentName: name,
            parentName: pName,
            parentPhone: pPhone,
            parentEmail: pEmail,
            stopName: stopName,
            matchedStopId: matchedStop.stopId.isNotEmpty
                ? matchedStop.stopId
                : null,
          ),
        );
      }

      setState(() {
        _parsedStudents = studentsList;
      });

      // Show dialog if there are mismatched rows
      final mismatched = studentsList
          .where((s) => s.matchedStopId == null)
          .toList();
      if (mismatched.isNotEmpty) {
        _showMismatchDialog(mismatched);
      } else {
        // Automatically save to database
        await _commitStudentsRoster();
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('CSV Import Error: $e')));
    } finally {
      setState(() => _isImporting = false);
    }
  }

  void _showMismatchDialog(List<CsvStudentRow> mismatched) {
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text('Fix Unresolved Stops (${mismatched.length})'),
              content: SizedBox(
                width: double.maxFinite,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: mismatched.length,
                  itemBuilder: (context, index) {
                    final student = mismatched[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${student.studentName} — Stop: "${student.stopName}"',
                            style: AppTextStyles.bodyMedium,
                          ),
                          const SizedBox(height: 4),
                          DropdownButtonFormField<String>(
                            initialValue: student.matchedStopId,
                            decoration: const InputDecoration(
                              labelText: 'Map to valid stop',
                            ),
                            items: _stops.map((stop) {
                              return DropdownMenuItem(
                                value: stop.stopId,
                                child: Text(stop.name),
                              );
                            }).toList(),
                            onChanged: (val) {
                              setDialogState(() {
                                student.matchedStopId = val;
                              });
                              setState(() {}); // refresh outer screen
                            },
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    // Check if all resolved
                    final stillMismatched = mismatched.any(
                      (s) => s.matchedStopId == null,
                    );
                    if (stillMismatched) {
                      if (!mounted) return;
                      if (!mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Please resolve all stop mismatches first.',
                          ),
                        ),
                      );
                      return;
                    }
                    Navigator.of(context).pop();
                    _commitStudentsRoster();
                  },
                  child: const Text('Confirm Import'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _commitStudentsRoster() async {
    final readyList = _parsedStudents
        .where((s) => s.matchedStopId != null)
        .toList();
    if (readyList.isEmpty) return;

    final routeId = ref.read(guidedFlowRouteIdProvider)!;
    final repo = ref.read(adminRepositoryProvider);

    final List<StudentModel> dbStudents = [];
    final List<ParentInvite> dbInvites = [];

    for (final parsed in readyList) {
      final studentId =
          'student_${DateTime.now().millisecondsSinceEpoch}_${readyList.indexOf(parsed)}';
      dbStudents.add(
        StudentModel(
          studentId: studentId,
          schoolId: '',
          name: parsed.studentName,
          parentId:
              'parent_${DateTime.now().millisecondsSinceEpoch}_${readyList.indexOf(parsed)}',
          busId: _selectedBusId!,
          defaultStopId: parsed.matchedStopId!,
        ),
      );

      dbInvites.add(
        ParentInvite(
          inviteId:
              'invite_${DateTime.now().millisecondsSinceEpoch}_${readyList.indexOf(parsed)}',
          schoolId: '',
          studentId: studentId,
          phone: parsed.parentPhone.isEmpty ? null : parsed.parentPhone,
          email: parsed.parentEmail.isEmpty ? null : parsed.parentEmail,
          createdAt: DateTime.now(),
        ),
      );
    }

    try {
      await repo.assignStudentsToRoute(routeId, dbStudents);
      await repo.createParentInvites(dbInvites);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Successfully imported ${readyList.length} students & saved invite records!',
          ),
          backgroundColor: AppColors.emerald,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to commit roster: $e')));
    }
  }

  Widget _buildBottomNav(int step) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s16,
        vertical: AppSpacing.s12,
      ),
      color: AppColors.bgSecondary,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (step > 0)
            AppButton(
              label: 'Back',
              onPressed: () {
                ref.read(guidedFlowCurrentStepProvider.notifier).state =
                    step - 1;
              },
              variant: AppButtonVariant.secondary,
            )
          else
            const SizedBox.shrink(),
          AppButton(
            label: step == 3 ? 'Activate Route' : 'Next Step',
            onPressed: _isAdvancing ? null : _handleNext,
            variant: AppButtonVariant.primary,
          ),
        ],
      ),
    );
  }
}
