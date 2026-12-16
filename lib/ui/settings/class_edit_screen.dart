import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../domain/email_address.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/dialogs.dart';
import '../widgets/email_check.dart';
import '../widgets/email_fields.dart';

/// Add a new class (when [existing] is null) or edit an existing one.
class ClassEditScreen extends StatefulWidget {
  const ClassEditScreen({super.key, this.existing});

  final SchoolClass? existing;

  @override
  State<ClassEditScreen> createState() => _ClassEditScreenState();
}

class _ClassEditScreenState extends State<ClassEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _subject = TextEditingController(
    text: widget.existing?.subjectName,
  );
  late final _teacherName = TextEditingController(
    text: widget.existing?.teacherName,
  );
  late final _teacherEmail = TextEditingController(
    text: widget.existing?.teacherEmail,
  );
  late List<String> _additionalTo = [
    ...?widget.existing?.additionalTeacherEmails,
  ];
  late List<String> _cc = [...?widget.existing?.ccEmails];

  @override
  void dispose() {
    _subject.dispose();
    _teacherName.dispose();
    _teacherEmail.dispose();
    super.dispose();
  }

  bool _isTeacher(String normalizedEmail) =>
      normalizedEmail == EmailAddress.normalize(_teacherEmail.text) ||
      _additionalTo.any((e) => EmailAddress.normalize(e) == normalizedEmail);

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final state = context.read<AppState>();
    final name = _subject.text.trim();

    if (state.isDuplicateClassName(name, exceptId: widget.existing?.id)) {
      final ok = await confirmAction(
        context,
        title: 'Class already exists',
        message:
            'You already have a class called “$name”. '
            'Save another one with the same name?',
        confirmLabel: 'Save anyway',
      );
      if (!ok || !mounted) return;
    }

    if (_teacherEmail.text.trim().isEmpty) {
      final ok = await confirmAction(
        context,
        title: 'No teacher email',
        message:
            'Assignments can’t be sent for this class until it has a '
            'teacher email address. Save it anyway?',
        confirmLabel: 'Save anyway',
      );
      if (!ok || !mounted) return;
    }

    // A new or changed teacher address gets the typo and domain checks.
    var teacherEmail = _teacherEmail.text.trim();
    final unchanged =
        EmailAddress.normalize(teacherEmail) ==
        EmailAddress.normalize(widget.existing?.teacherEmail ?? '');
    if (teacherEmail.isNotEmpty && !unchanged) {
      final checked = await checkEmailBeforeSaving(context, teacherEmail);
      if (checked == null || !mounted) return;
      teacherEmail = checked;
      _teacherEmail.text = checked;
    }

    await state.saveClass(
      SchoolClass(
        id: widget.existing?.id,
        subjectName: name,
        teacherName: _teacherName.text,
        teacherEmail: teacherEmail,
        additionalTeacherEmails: _additionalTo,
        ccEmails: _cc,
        active: widget.existing?.active ?? true,
        sortOrder: widget.existing?.sortOrder ?? 0,
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'Add Class' : 'Edit Class'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(kGap),
            children: [
              TextFormField(
                controller: _subject,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Class or subject *',
                  hintText: 'e.g. Chemistry',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Enter the class name.'
                    : null,
              ),
              const SizedBox(height: kGap),
              TextFormField(
                controller: _teacherName,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Teacher name (optional)',
                ),
              ),
              const SizedBox(height: kGap),
              TextFormField(
                controller: _teacherEmail,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                decoration: const InputDecoration(
                  labelText: 'Teacher email',
                  helperText: 'Assignments are sent To this address.',
                ),
                validator: optionalEmailValidator,
              ),
              const SizedBox(height: kGap * 1.5),
              Text('Other teachers (optional)', style: textTheme.titleMedium),
              const Text('Also sent To these addresses.'),
              const SizedBox(height: 8),
              EmailListEditor(
                emails: _additionalTo,
                onChanged: (list) => setState(() => _additionalTo = list),
                addLabel: 'Another teacher’s email',
                extraCheck: (key) =>
                    key == EmailAddress.normalize(_teacherEmail.text)
                    ? 'That’s already the main teacher’s address.'
                    : null,
              ),
              const SizedBox(height: kGap * 1.5),
              Text(
                'CC for this class only (optional)',
                style: textTheme.titleMedium,
              ),
              const Text(
                'Copied on every assignment for this class, in addition to '
                'your default CC recipients.',
              ),
              const SizedBox(height: 8),
              EmailListEditor(
                emails: _cc,
                onChanged: (list) => setState(() => _cc = list),
                addLabel: 'CC email',
                extraCheck: (key) => _isTeacher(key)
                    ? 'Teachers already get the email directly.'
                    : null,
              ),
              const SizedBox(height: kGap * 1.5),
              FilledButton(onPressed: _save, child: const Text('Save Class')),
            ],
          ),
        ),
      ),
    );
  }
}
