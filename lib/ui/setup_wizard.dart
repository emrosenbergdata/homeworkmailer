import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets/email_check.dart';
import 'widgets/dialogs.dart';
import 'settings/email_account_screen.dart';
import 'widgets/email_fields.dart';
import 'widgets/profile_fields.dart';

/// First-launch setup (spec §2.5). Collects the minimum needed and lets the
/// user skip optional items; everything can be changed later in Settings.
class SetupWizard extends StatefulWidget {
  const SetupWizard({super.key});

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  static const _stepCount = 5;

  int _step = 0;
  bool _saving = false;

  final _profileFormKey = GlobalKey<FormState>();
  final _classFormKey = GlobalKey<FormState>();
  final _profile = ProfileControllers();
  final _subject = TextEditingController();
  final _teacherName = TextEditingController();
  final _teacherEmail = TextEditingController();
  final List<SchoolClass> _classes = [];
  List<String> _cc = [];

  @override
  void dispose() {
    _profile.dispose();
    _subject.dispose();
    _teacherName.dispose();
    _teacherEmail.dispose();
    super.dispose();
  }

  bool get _isLastStep => _step == _stepCount - 1;

  bool get _classFieldsEmpty =>
      _subject.text.trim().isEmpty &&
      _teacherName.text.trim().isEmpty &&
      _teacherEmail.text.trim().isEmpty;

  /// Checks the class fields and, if they're valid, adds the class to the
  /// list and clears the fields for the next one. Returns true if added.
  Future<bool> _addClass() async {
    if (!_classFormKey.currentState!.validate()) return false;
    final name = _subject.text.trim();
    final key = name.toLowerCase();
    if (_classes.any((c) => c.subjectName.toLowerCase() == key)) {
      final ok = await confirmAction(
        context,
        title: 'Class already added',
        message:
            'You already added a class called “$name”. '
            'Add another one with the same name?',
        confirmLabel: 'Add anyway',
      );
      if (!ok || !mounted) return false;
    }
    final teacherEmail = await checkEmailBeforeSaving(
      context,
      _teacherEmail.text,
    );
    if (teacherEmail == null || !mounted) return false;
    setState(() {
      _classes.add(
        SchoolClass(
          subjectName: name,
          teacherName: _teacherName.text.trim(),
          teacherEmail: teacherEmail,
        ),
      );
    });
    _subject.clear();
    _teacherName.clear();
    _teacherEmail.clear();
    // Clears "required" errors so the empty fields are ready for the next one.
    _classFormKey.currentState!.reset();
    return true;
  }

  Future<void> _next() async {
    if (_step == 1 && !_profileFormKey.currentState!.validate()) return;
    if (_step == 2) {
      if (!_classFieldsEmpty) {
        // A class typed in but not added yet: add it rather than lose it.
        if (!await _addClass() || !mounted) return;
      } else if (_classes.isEmpty) {
        // At least one class is required; show what's missing.
        _classFormKey.currentState!.validate();
        return;
      }
    }
    if (!_isLastStep) {
      setState(() => _step++);
      return;
    }
    setState(() => _saving = true);
    final state = context.read<AppState>();
    await state.saveProfile(_profile.toProfile());
    for (final schoolClass in _classes) {
      await state.saveClass(schoolClass);
    }
    for (final email in _cc) {
      await state.addGlobalCc(email);
    }
    // Switches the app to the home screen.
    await state.completeSetup();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            LinearProgressIndicator(value: (_step + 1) / _stepCount),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(kGap * 1.5),
                children: [_buildStep(context)],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(kGap),
              child: Row(
                children: [
                  if (_step > 0) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _saving
                            ? null
                            : () => setState(() => _step--),
                        child: const Text('Back'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _next,
                      child: Text(_isLastStep ? 'Finish' : 'Next'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final account = context.watch<AppState>().emailAccount;
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(bottom: kGap),
      child: Text(text, style: textTheme.headlineSmall),
    );

    switch (_step) {
      case 0:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Welcome to HomeworkMailer', style: textTheme.headlineMedium),
            const SizedBox(height: kGap),
            const Text(
              'Let’s get set up. It takes about two minutes, and a parent or '
              'guardian can help.',
            ),
            const SizedBox(height: kGap),
            const Text('You’ll add:'),
            const SizedBox(height: 8),
            const Text('•  The student’s name'),
            const Text('•  A class and its teacher’s email'),
            const Text('•  Anyone who should get a copy (optional)'),
            const SizedBox(height: kGap),
            const Text('You can change all of this later in Settings.'),
          ],
        );
      case 1:
        return Form(
          key: _profileFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading('About the student'),
              ProfileFields(controllers: _profile),
            ],
          ),
        );
      case 2:
        return Form(
          key: _classFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading('Add your classes'),
              const Text(
                'Add each class and its teacher, then tap Add Class. Add as '
                'many as you like now, or add more later in Settings.',
              ),
              const SizedBox(height: kGap),
              for (var i = 0; i < _classes.length; i++)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.school_outlined),
                    title: Text(_classes[i].subjectName),
                    subtitle: Text(
                      [
                        if (_classes[i].teacherName?.isNotEmpty ?? false)
                          _classes[i].teacherName!,
                        _classes[i].teacherEmail!,
                      ].join(' · '),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: 'Remove ${_classes[i].subjectName}',
                      onPressed: () => setState(() => _classes.removeAt(i)),
                    ),
                  ),
                ),
              if (_classes.isNotEmpty) const SizedBox(height: kGap),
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
                decoration: const InputDecoration(labelText: 'Teacher email *'),
                validator: requiredEmailValidator,
              ),
              const SizedBox(height: kGap),
              FilledButton.tonalIcon(
                onPressed: _addClass,
                icon: const Icon(Icons.add),
                label: const Text('Add Class'),
              ),
            ],
          ),
        );
      case 3:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading('Who should get a copy?'),
            const Text(
              'Optional. Add parents or guardians to copy them on every '
              'assignment.',
            ),
            const SizedBox(height: kGap),
            EmailListEditor(
              emails: _cc,
              onChanged: (list) => setState(() => _cc = list),
              addLabel: 'CC email',
            ),
          ],
        );
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading('Student email account'),
            const Text(
              'Assignments will be sent from the student’s own Gmail account.',
            ),
            const SizedBox(height: kGap),
            if (account == null) ...[
              FilledButton.icon(
                onPressed: _saving
                    ? null
                    : () =>
                          connectEmailAccount(context, pendingCcAddresses: _cc),
                icon: const Icon(Icons.login),
                label: const Text('Connect Gmail'),
              ),
              const SizedBox(height: 8),
              const Text(
                'You can also skip this and connect later in Settings.',
              ),
            ] else
              Card(
                child: ListTile(
                  leading: const Icon(Icons.check_circle),
                  title: const Text('Sending from'),
                  subtitle: Text(account.email),
                ),
              ),
            const SizedBox(height: kGap),
            const ConnectEmailExplanation(),
          ],
        );
    }
  }
}
