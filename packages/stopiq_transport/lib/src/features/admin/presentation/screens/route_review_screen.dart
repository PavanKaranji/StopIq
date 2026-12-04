import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../../../../maps/transport_map.dart';
import '../../../admin/domain/route_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:stopiq_transport/src/core/design/design_tokens.dart';
import 'package:stopiq_transport/src/core/design/app_text_styles.dart';
import 'package:stopiq_transport/src/core/widgets/app_button.dart';
import 'package:stopiq_transport/src/core/widgets/app_card.dart';
import 'package:stopiq_transport/src/core/widgets/status_pill.dart';
import 'package:stopiq_transport/src/features/admin/presentation/admin_providers.dart';
import 'package:stopiq_transport/src/features/driver/domain/route_submission_model.dart';

class RouteReviewScreen extends ConsumerStatefulWidget {
  final RouteSubmission submission;

  const RouteReviewScreen({super.key, required this.submission});

  @override
  ConsumerState<RouteReviewScreen> createState() => _RouteReviewScreenState();
}

class _RouteReviewScreenState extends ConsumerState<RouteReviewScreen> {
  late List<Map<String, dynamic>> _stops;
  final _notesController = TextEditingController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    // Create a mutable copy of stops list
    _stops = List<Map<String, dynamic>>.from(
      widget.submission.stops.map((s) => Map<String, dynamic>.from(s)),
    );
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  void _adjustCoordinate(int index, String field, double delta) {
    setState(() {
      _stops[index][field] = (_stops[index][field] as double) + delta;
    });
  }

  void _adjustRadius(int index, int delta) {
    setState(() {
      int current = (_stops[index]['radiusMeters'] as num?)?.toInt() ?? 50;
      _stops[index]['radiusMeters'] = (current + delta).clamp(10, 500);
    });
  }

  void _renameStop(int index, String newName) {
    setState(() {
      _stops[index]['name'] = newName;
    });
  }

  void _deleteStop(int index) {
    if (_stops.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cannot delete the last remaining stop.')),
      );
      return;
    }
    setState(() {
      _stops.removeAt(index);
      // Re-assign sequence numbers
      for (int i = 0; i < _stops.length; i++) {
        _stops[i]['sequence'] = i + 1;
      }
    });
  }

  Future<void> _submitReview(String status) async {
    setState(() => _isSaving = true);
    final repo = ref.read(adminRepositoryProvider);
    final notes = _notesController.text.trim();

    try {
      await repo.updateSubmissionReview(
        widget.submission.submissionId,
        status: status,
        editedStops: _stops,
        reviewNotes: notes.isNotEmpty ? notes : null,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Submission marked as ${status.replaceAll('_', ' ')}',
            ),
          ),
        );
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Review submit failed: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      appBar: AppBar(title: Text('Review Route Submission')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Details
              AppCard(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              widget.submission.routeName,
                              style: AppTextStyles.h2,
                            ),
                          ),
                          StatusPill(
                            label: 'Pending Review',
                            color: AppColors.arrivalAlert,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Submitted by: ${widget.submission.submittedBy} on ${widget.submission.submittedAt.day}/${widget.submission.submittedAt.month}/${widget.submission.submittedAt.year}',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      if (widget.submission.parentRouteId != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Revision of existing Route ID: ${widget.submission.parentRouteId}',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.arrivalAlert,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.s20),

              // Recorded coordinates and draggable ordered stops.
              Text(
                'Recorded Route Canvas (Simplified Preview)',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.s8),
              Container(
                height: 180,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppColors.bgSecondary,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.divider),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: TransportMap(
                    path: widget.submission.rawPolyline
                        .map(
                          (p) => LatLng(
                            (p['lat'] as num).toDouble(),
                            (p['lng'] as num).toDouble(),
                          ),
                        )
                        .toList(),
                    stops: _stops
                        .asMap()
                        .entries
                        .map(
                          (e) => RouteStop.fromJson({
                            ...e.value,
                            'stopId':
                                e.value['stopId'] ??
                                '${widget.submission.submissionId}_stop_${e.key + 1}',
                            'scheduledTime':
                                e.value['scheduledTime'] ?? '08:00',
                          }),
                        )
                        .toList(),
                    onStopDrag: (id, p) => setState(() {
                      final i = _stops.indexWhere((s) => s['stopId'] == id);
                      if (i >= 0) {
                        _stops[i]['lat'] = p.latitude;
                        _stops[i]['lng'] = p.longitude;
                      }
                    }),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.s20),

              // Review Stops editor
              Text('Stops Editor', style: AppTextStyles.bodyMedium),
              const SizedBox(height: AppSpacing.s8),
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _stops.length,
                onReorder: (oldIdx, newIdx) {
                  setState(() {
                    if (newIdx > oldIdx) newIdx -= 1;
                    final item = _stops.removeAt(oldIdx);
                    _stops.insert(newIdx, item);
                    // Re-assign sequence numbers
                    for (int i = 0; i < _stops.length; i++) {
                      _stops[i]['sequence'] = i + 1;
                    }
                  });
                },
                itemBuilder: (context, index) {
                  final stop = _stops[index];
                  final stopName = stop['name'] as String;
                  final radius = (stop['radiusMeters'] as num?)?.toInt() ?? 50;

                  return Padding(
                    key: ValueKey('stop_item_${stop['sequence']}_$index'),
                    padding: const EdgeInsets.only(bottom: 12.0),
                    child: AppCard(
                      child: Padding(
                        padding: const EdgeInsets.all(12.0),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  backgroundColor: AppColors.bgSecondary,
                                  child: Text(
                                    '${stop['sequence']}',
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      color: AppColors.emerald,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextFormField(
                                    initialValue: stopName,
                                    style: AppTextStyles.bodyMedium,
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      border: InputBorder.none,
                                    ),
                                    onChanged: (val) =>
                                        _renameStop(index, val.trim()),
                                  ),
                                ),
                                Icon(
                                  Icons.drag_indicator,
                                  color: AppColors.textDisabled,
                                ),
                              ],
                            ),
                            Divider(color: AppColors.divider, height: 16),

                            // Radius & Location Tweaking
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Radius: $radius meters',
                                      style: AppTextStyles.caption,
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        IconButton(
                                          icon: Icon(
                                            Icons.remove_circle_outline,
                                            size: 20,
                                            color: AppColors.textSecondary,
                                          ),
                                          onPressed: () =>
                                              _adjustRadius(index, -10),
                                        ),
                                        IconButton(
                                          icon: Icon(
                                            Icons.add_circle_outline,
                                            size: 20,
                                            color: AppColors.emerald,
                                          ),
                                          onPressed: () =>
                                              _adjustRadius(index, 10),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      'Tweak Coordinates',
                                      style: AppTextStyles.caption,
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        // Adjust Latitude slightly (mock dragging)
                                        OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            minimumSize: Size.zero,
                                          ),
                                          onPressed: () => _adjustCoordinate(
                                            index,
                                            'lat',
                                            0.0001,
                                          ),
                                          child: const Text(
                                            'Lat +',
                                            style: TextStyle(fontSize: 10),
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            minimumSize: Size.zero,
                                          ),
                                          onPressed: () => _adjustCoordinate(
                                            index,
                                            'lat',
                                            -0.0001,
                                          ),
                                          child: const Text(
                                            'Lat -',
                                            style: TextStyle(fontSize: 10),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),

                            // Delete Button
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 16,
                                  color: AppColors.critical,
                                ),
                                label: Text(
                                  'Delete Stop',
                                  style: AppTextStyles.caption.copyWith(
                                    color: AppColors.critical,
                                  ),
                                ),
                                onPressed: () => _deleteStop(index),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: AppSpacing.s20),

              // Review Notes input
              Text(
                'Review Notes (Required for Reject / Needs Changes)',
                style: AppTextStyles.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.s8),
              TextField(
                controller: _notesController,
                maxLines: 3,
                style: AppTextStyles.body,
                decoration: InputDecoration(
                  hintText:
                      'Enter specific details regarding changes required or reasons for rejection.',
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
              const SizedBox(height: AppSpacing.s24),

              // Action buttons
              _isSaving
                  ? const Center(child: CircularProgressIndicator())
                  : Column(
                      children: [
                        AppButton(
                          label: 'Approve & Promote Route',
                          onPressed: () => _submitReview('approved'),
                          variant: AppButtonVariant.primary,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: AppButton(
                                label: 'Request Changes',
                                onPressed: () {
                                  if (_notesController.text.trim().isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Please enter review notes to request changes.',
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  _submitReview('needs_changes');
                                },
                                variant: AppButtonVariant.secondary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: AppButton(
                                label: 'Reject Entirely',
                                onPressed: () {
                                  if (_notesController.text.trim().isEmpty) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Please enter review notes to reject.',
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  _submitReview('rejected');
                                },
                                variant: AppButtonVariant.secondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
