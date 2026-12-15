import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../domain/email_address.dart';
import '../../state/app_state.dart';
import '../settings/classes_screen.dart';
import '../theme.dart';
import '../widgets/email_fields.dart';
import 'open_assignment.dart';

/// Pick the class, name the assignment and say how many pages (spec §3.2).
class NewAssignmentScreen extends StatefulWidget {
  const NewAssignmentScreen({super.key});

  @override
  State<NewAssignmentScreen> createState() => _NewAssignmentScreenState();
}

class _NewAssignmentScreenState extends State<NewAssignmentScreen> {
  static const _maxPages = 30;

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  int? _classId;
  int _pages = 1;
  final Set<String> _removedCc = {};
  List<String> _extraCc = [];
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    final usable = _usableClasses(context.read<AppState>());
    if (usable.length == 1) _classId = usable.single.id;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  List<SchoolClass> _usableClasses(AppState state) =>
      state.activeClasses.where((c) => c.hasValidTeacherEmail).toList();

  Future<void> _start(SchoolClass schoolClass) async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _starting = true);
    final state = context.read<AppState>();
    final id = await state.submissions.create(
      classId: schoolClass.id!,
      className: schoolClass.subjectName,
      assignmentName: _name.text,
      expectedPages: _pages,
      extraCc: _extraCc,
      removedCc: _removedCc.toList(),
    );
    await state.reloadSubmissions();
    if (!mounted) return;
    await openAssignment(context, id, replaceCurrent: true);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final classes = _usableClasses(state);
    final selected = state.classById(_classId);
    final textTheme = Theme.of(context).textTheme;

    if (classes.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('New Assignment')),
        body: Padding(
          padding: const EdgeInsets.all(kGap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('First add a class with a teacher email address.'),
              const SizedBox(height: kGap),
              FilledButton(
                onPressed: () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => const ClassesScreen(),
                  ),
                ),
                child: const Text('Go to Classes & Teachers'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('New Assignment')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(kGap),
            children: [
              Text('Which class?', style: textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in classes)
                    ChoiceChip(
                      label: Text(c.subjectName),
                      labelStyle: textTheme.titleMedium,
                      padding: const EdgeInsets.all(10),
                      selected: c.id == _classId,
                      onSelected: (_) => setState(() {
                        _classId = c.id;
                        _removedCc.clear();
                      }),
                    ),
                ],
              ),
              if (selected != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Goes to: ${[selected.teacherEmail!, ...selected.additionalTeacherEmails].join(', ')}',
                ),
              ],
              const SizedBox(height: kGap * 1.5),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Assignment name *',
                  hintText: 'e.g. Chapter 6 worksheet',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Enter the assignment name.'
                    : null,
              ),
              const SizedBox(height: kGap * 1.5),
              Text('How many pages?', style: textTheme.titleMedium),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton.filledTonal(
                    iconSize: 32,
                    tooltip: 'One fewer page',
                    onPressed: _pages > 1
                        ? () => setState(() => _pages--)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(
                      '$_pages',
                      textAlign: TextAlign.center,
                      style: textTheme.displaySmall,
                      semanticsLabel: '$_pages pages',
                    ),
                  ),
                  IconButton.filledTonal(
                    iconSize: 32,
                    tooltip: 'One more page',
                    onPressed: _pages < _maxPages
                        ? () => setState(() => _pages++)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              if (selected != null) ..._ccSection(state, selected, textTheme),
              const SizedBox(height: kGap * 1.5),
              FilledButton.icon(
                onPressed: (selected == null || _starting)
                    ? null
                    : () => _start(selected),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Start Taking Photos'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _ccSection(
    AppState state,
    SchoolClass selected,
    TextTheme textTheme,
  ) {
    final defaults = state.defaultCcFor(selected);
    bool isTeacher(String key) =>
        key == EmailAddress.normalize(selected.teacherEmail!) ||
        selected.additionalTeacherEmails.any(
          (e) => EmailAddress.normalize(e) == key,
        );
    return [
      const SizedBox(height: kGap * 1.5),
      Text('Copies go to', style: textTheme.titleMedium),
      const Text('Tap a name to leave them off this assignment only.'),
      const SizedBox(height: 8),
      if (defaults.isEmpty && _extraCc.isEmpty) const Text('No one.'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final email in defaults)
            FilterChip(
              label: Text(email),
              selected: !_removedCc.contains(EmailAddress.normalize(email)),
              onSelected: (include) => setState(() {
                final key = EmailAddress.normalize(email);
                include ? _removedCc.remove(key) : _removedCc.add(key);
              }),
            ),
          for (final email in _extraCc)
            InputChip(
              label: Text(email),
              selected: true,
              onDeleted: () =>
                  setState(() => _extraCc = [..._extraCc]..remove(email)),
            ),
        ],
      ),
      const SizedBox(height: 8),
      EmailAddField(
        label: 'Add a CC for this assignment only',
        onAdd: (email) {
          final key = EmailAddress.normalize(email);
          if (isTeacher(key)) return 'Teachers already get the email directly.';
          if ([
            ...defaults,
            ..._extraCc,
          ].any((e) => EmailAddress.normalize(e) == key)) {
            return 'That address is already included.';
          }
          setState(() => _extraCc = [..._extraCc, email]);
          return null;
        },
      ),
    ];
  }
}
