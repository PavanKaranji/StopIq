import 'package:flutter/foundation.dart';

@immutable
class StudentModel {
  final String studentId;
  final String schoolId;
  final String name;
  final String parentId;
  final String busId;
  final String defaultStopId;
  final String? photoUrl;

  const StudentModel({
    required this.studentId,
    required this.schoolId,
    required this.name,
    required this.parentId,
    required this.busId,
    required this.defaultStopId,
    this.photoUrl,
  });

  Map<String, dynamic> toJson() {
    return {
      'studentId': studentId,
      'schoolId': schoolId,
      'name': name,
      'parentId': parentId,
      'busId': busId,
      'defaultStopId': defaultStopId,
      'photoUrl': photoUrl,
    };
  }

  factory StudentModel.fromJson(Map<String, dynamic> json) {
    return StudentModel(
      studentId: json['studentId'] as String,
      schoolId: json['schoolId'] as String,
      name: json['name'] as String,
      parentId: json['parentId'] as String,
      busId: json['busId'] as String,
      defaultStopId: json['defaultStopId'] as String,
      photoUrl: json['photoUrl'] as String?,
    );
  }

  StudentModel copyWith({
    String? studentId,
    String? schoolId,
    String? name,
    String? parentId,
    String? busId,
    String? defaultStopId,
    String? photoUrl,
  }) {
    return StudentModel(
      studentId: studentId ?? this.studentId,
      schoolId: schoolId ?? this.schoolId,
      name: name ?? this.name,
      parentId: parentId ?? this.parentId,
      busId: busId ?? this.busId,
      defaultStopId: defaultStopId ?? this.defaultStopId,
      photoUrl: photoUrl ?? this.photoUrl,
    );
  }
}
