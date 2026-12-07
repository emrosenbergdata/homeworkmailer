import 'package:material_ui/material_ui.dart';

/// Shows a yes/no dialog. Returns true only if the user confirms.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(
            confirmLabel,
            style: destructive
                ? TextStyle(color: Theme.of(dialogContext).colorScheme.error)
                : null,
          ),
        ),
      ],
    ),
  );
  return result ?? false;
}
