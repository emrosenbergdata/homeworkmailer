import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import 'theme.dart';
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

  Future<void> _next() async {
    if (_step == 1 && !_profileFormKey.currentState!.validate()) return;
    if (_step == 2 && !_classFormKey.currentState!.validate()) return;
    if (!_isLastStep) {
      setState(() => _step++);
      return;
    }
    setState(() => _saving = true);
    final state = context.read<AppState>();
    await state.saveProfile(_profile.toProfile());
    await state.saveClass(SchoolClass(
      subjectName: _subject.text.trim(),
      teacherName: _teacherName.text,
      teacherEmail: _teacherEmail.text,
    ));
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
                        onPressed:
                            _saving ? null : () => setState(() => _step--),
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
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(bottom: kGap),
          child: Text(text, style: textTheme.headlineSmall),
        );

    switch (_step) {
      case 0:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Welcome to HomeworkMailer',
                style: textTheme.headlineMedium),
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
              heading('Add a class'),
              const Text('You can add more classes later in Settings.'),
              const SizedBox(height: kGap),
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
                  labelText: 'Teacher email *',
                ),
                validator: requiredEmailValidator,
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
            const Text(
              'Connecting Gmail is coming in the next version of the app. '
              'You can finish setup now and connect it later in Settings.',
            ),
          ],
        );
    }
  }
}
