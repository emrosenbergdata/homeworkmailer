import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/app_state.dart';

/// Lets the student pick one of their classes. Classes without a teacher
/// email are shown but can't be picked. [currentClassId] is marked.
Future<SchoolClass?> pickClass(
  BuildContext context, {
  required String title,
  int? currentClassId,
}) {
  final classes = context.read<AppState>().activeClasses;
  return showDialog<SchoolClass>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text(title),
      children: [
        for (final c in classes)
          ListTile(
            enabled: c.hasValidTeacherEmail,
            leading: Icon(
              c.id == currentClassId
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
            ),
            title: Text(c.subjectName),
            subtitle: Text(
              c.hasValidTeacherEmail
                  ? (c.teacherName?.trim().isNotEmpty ?? false)
                        ? c.teacherName!
                        : c.teacherEmail!
                  : 'No teacher email yet',
            ),
            onTap: () => Navigator.pop(dialogContext, c),
          ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}
