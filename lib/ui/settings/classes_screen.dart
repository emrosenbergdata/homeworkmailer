import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/dialogs.dart';
import 'class_edit_screen.dart';

class ClassesScreen extends StatelessWidget {
  const ClassesScreen({super.key});

  static void openEditor(BuildContext context, [SchoolClass? existing]) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ClassEditScreen(existing: existing),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final active = state.activeClasses;
    final archived = state.archivedClasses;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Classes & Teachers')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('Add Class'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(kGap, kGap, kGap, 96),
          children: [
            if (active.isEmpty)
              const Text('No classes yet. Tap Add Class to create one.')
            else ...[
              Text(
                'Tap a class to edit it. Drag the handle to change the order.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                onReorderItem: state.reorderActiveClasses,
                children: [
                  for (var i = 0; i < active.length; i++)
                    _ClassTile(
                      key: ValueKey(active[i].id),
                      schoolClass: active[i],
                      index: i,
                    ),
                ],
              ),
            ],
            if (archived.isNotEmpty) ...[
              const SizedBox(height: kGap),
              Text('Archived', style: textTheme.titleMedium),
              Text(
                'Archived classes are hidden from the main screen but keep '
                'their history.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              for (final c in archived)
                _ClassTile(key: ValueKey(c.id), schoolClass: c),
            ],
          ],
        ),
      ),
    );
  }
}

enum _ClassAction { edit, archive, restore, delete }

class _ClassTile extends StatelessWidget {
  const _ClassTile({super.key, required this.schoolClass, this.index});

  final SchoolClass schoolClass;

  /// Position in the reorderable list; null for archived classes.
  final int? index;

  Future<void> _onAction(BuildContext context, _ClassAction action) async {
    final state = context.read<AppState>();
    final id = schoolClass.id!;
    switch (action) {
      case _ClassAction.edit:
        ClassesScreen.openEditor(context, schoolClass);
      case _ClassAction.archive:
        await state.setClassActive(id, active: false);
      case _ClassAction.restore:
        await state.setClassActive(id, active: true);
      case _ClassAction.delete:
        final ok = await confirmAction(
          context,
          title: 'Delete ${schoolClass.subjectName}?',
          message: 'This removes the class and its teacher and CC '
              'addresses. To hide it but keep it, use Archive instead.',
          confirmLabel: 'Delete',
          destructive: true,
        );
        if (ok) await state.deleteClass(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final teacher = schoolClass.teacherName;
    final email = schoolClass.teacherEmail;
    final Widget subtitle = schoolClass.hasValidTeacherEmail
        ? Text(teacher == null ? email! : '$teacher · $email')
        : Text(
            'Needs a teacher email',
            style: TextStyle(color: colors.error),
          );

    return Card(
      child: ListTile(
        leading: index == null
            ? const Icon(Icons.archive_outlined)
            : ReorderableDragStartListener(
                index: index!,
                child: const Icon(Icons.drag_handle),
              ),
        title: Text(schoolClass.subjectName),
        subtitle: subtitle,
        onTap: () => ClassesScreen.openEditor(context, schoolClass),
        trailing: PopupMenuButton<_ClassAction>(
          tooltip: 'More options',
          onSelected: (action) => _onAction(context, action),
          itemBuilder: (_) => [
            const PopupMenuItem(value: _ClassAction.edit, child: Text('Edit')),
            if (schoolClass.active)
              const PopupMenuItem(
                value: _ClassAction.archive,
                child: Text('Archive'),
              )
            else
              const PopupMenuItem(
                value: _ClassAction.restore,
                child: Text('Restore'),
              ),
            const PopupMenuItem(
              value: _ClassAction.delete,
              child: Text('Delete'),
            ),
          ],
        ),
      ),
    );
  }
}
