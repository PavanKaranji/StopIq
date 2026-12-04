import 'package:flutter/foundation.dart';

@immutable
class RouteSubmission {
  final String submissionId;
  final String schoolId;
  final String routeName;
  final String submittedBy;
  final DateTime submittedAt;
  final List<Map<String, dynamic>> rawPolyline;
  final List<Map<String, dynamic>> stops;
  final String
  status; // 'pending_approval' | 'approved' | 'rejected' | 'needs_changes'
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final String? reviewNotes;
  final String? parentRouteId;

  const RouteSubmission({
    required this.submissionId,
    required this.schoolId,
    required this.routeName,
    required this.submittedBy,
    required this.submittedAt,
    required this.rawPolyline,
    required this.stops,
    this.status = 'pending_approval',
    this.reviewedBy,
    this.reviewedAt,
    this.reviewNotes,
    this.parentRouteId,
  });

  Map<String, dynamic> toJson() {
    return {
      'submissionId': submissionId,
      'schoolId': schoolId,
      'routeName': routeName,
      'submittedBy': submittedBy,
      'submittedAt': submittedAt.toIso8601String(),
      'rawPolyline': rawPolyline,
      'stops': stops,
      'status': status,
      'reviewedBy': reviewedBy,
      'reviewedAt': reviewedAt?.toIso8601String(),
      'reviewNotes': reviewNotes,
      'parentRouteId': parentRouteId,
    };
  }

  factory RouteSubmission.fromJson(Map<String, dynamic> json) {
    return RouteSubmission(
      submissionId: json['submissionId'] as String? ?? '',
      schoolId: json['schoolId'] as String? ?? '',
      routeName: json['routeName'] as String? ?? '',
      submittedBy: json['submittedBy'] as String? ?? '',
      submittedAt: json['submittedAt'] != null
          ? DateTime.parse(json['submittedAt'] as String)
          : DateTime.now(),
      rawPolyline:
          (json['rawPolyline'] as List?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          [],
      stops:
          (json['stops'] as List?)
              ?.map((e) => Map<String, dynamic>.from(e as Map))
              .toList() ??
          [],
      status: json['status'] as String? ?? 'pending_approval',
      reviewedBy: json['reviewedBy'] as String?,
      reviewedAt: json['reviewedAt'] != null
          ? DateTime.parse(json['reviewedAt'] as String)
          : null,
      reviewNotes: json['reviewNotes'] as String?,
      parentRouteId: json['parentRouteId'] as String?,
    );
  }

  RouteSubmission copyWith({
    String? submissionId,
    String? schoolId,
    String? routeName,
    String? submittedBy,
    DateTime? submittedAt,
    List<Map<String, dynamic>>? rawPolyline,
    List<Map<String, dynamic>>? stops,
    String? status,
    String? reviewedBy,
    DateTime? reviewedAt,
    String? reviewNotes,
    String? parentRouteId,
  }) {
    return RouteSubmission(
      submissionId: submissionId ?? this.submissionId,
      schoolId: schoolId ?? this.schoolId,
      routeName: routeName ?? this.routeName,
      submittedBy: submittedBy ?? this.submittedBy,
      submittedAt: submittedAt ?? this.submittedAt,
      rawPolyline: rawPolyline ?? this.rawPolyline,
      stops: stops ?? this.stops,
      status: status ?? this.status,
      reviewedBy: reviewedBy ?? this.reviewedBy,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      reviewNotes: reviewNotes ?? this.reviewNotes,
      parentRouteId: parentRouteId ?? this.parentRouteId,
    );
  }
}
