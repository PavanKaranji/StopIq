import 'package:flutter/material.dart';
import '../../../../operations/screens.dart';

class ManageStudentsScreen extends StatelessWidget {
  const ManageStudentsScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const OperationsScreen(kind: 'students');
}
