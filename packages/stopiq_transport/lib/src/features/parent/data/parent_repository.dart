import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../integration/tenant_context.dart';
import '../../admin/domain/student_model.dart';

class ParentRepository {
  final FirebaseFirestore firestore;
  ParentRepository(this.firestore);
  Stream<List<StudentModel>> watchChildren(TenantContext scope) {
    if (scope.role != 'parent') throw StateError('Parent scope required');
    return firestore
        .doc(scope.scopePath)
        .collection('students')
        .where('guardianUids', arrayContains: scope.uid)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((d) => StudentModel.fromJson(d.data()))
              .toList(),
        );
  }
}
