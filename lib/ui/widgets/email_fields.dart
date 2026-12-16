import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../domain/email_address.dart';
import 'email_check.dart';

/// Validator for a required email form field.
String? requiredEmailValidator(String? value) =>
    EmailAddress.validate(value ?? '');

/// Validator for an optional email form field: blank is allowed.
String? optionalEmailValidator(String? value) =>
    (value == null || value.trim().isEmpty)
    ? null
    : EmailAddress.validate(value);

/// A text field with an Add button. The address is syntax-checked first;
/// then [onAdd] runs and may return an error message to show instead.
class EmailAddField extends StatefulWidget {
  const EmailAddField({super.key, required this.label, required this.onAdd});

  final String label;
  final FutureOr<String?> Function(String email) onAdd;

  @override
  State<EmailAddField> createState() => _EmailAddFieldState();
}

class _EmailAddFieldState extends State<EmailAddField> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool _checking = false;

  Future<void> _add() async {
    if (_checking) return;
    final typed = _controller.text.trim();
    final syntaxError = EmailAddress.validate(typed);
    if (syntaxError != null) {
      setState(() => _error = syntaxError);
      return;
    }
    setState(() {
      _error = null;
      _checking = true;
    });
    final email = await checkEmailBeforeSaving(context, typed);
    if (!mounted) return;
    setState(() => _checking = false);
    if (email == null) return;
    final error = await widget.onAdd(email);
    if (!mounted) return;
    setState(() => _error = error);
    if (error == null) _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _add(),
            decoration: InputDecoration(
              labelText: widget.label,
              helperText: 'Tap + to add',
              errorText: _error,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: IconButton.filledTonal(
            onPressed: _checking ? null : _add,
            icon: _checking
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add),
            tooltip: 'Add',
            iconSize: 28,
          ),
        ),
      ],
    );
  }
}

/// Edits a list of email addresses held by the parent widget.
class EmailListEditor extends StatelessWidget {
  const EmailListEditor({
    super.key,
    required this.emails,
    required this.onChanged,
    required this.addLabel,
    this.extraCheck,
  });

  final List<String> emails;
  final ValueChanged<List<String>> onChanged;
  final String addLabel;

  /// Optional extra rule; receives the normalized address and returns an
  /// error message if it can't be added here.
  final String? Function(String normalizedEmail)? extraCheck;

  String? _tryAdd(String email) {
    final key = EmailAddress.normalize(email);
    if (emails.any((e) => EmailAddress.normalize(e) == key)) {
      return 'That address is already in the list.';
    }
    final error = extraCheck?.call(key);
    if (error != null) return error;
    onChanged([...emails, email]);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final email in emails)
          Card(
            child: ListTile(
              leading: const Icon(Icons.email_outlined),
              title: Text(email),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Remove $email',
                onPressed: () => onChanged([...emails]..remove(email)),
              ),
            ),
          ),
        const SizedBox(height: 8),
        EmailAddField(label: addLabel, onAdd: _tryAdd),
      ],
    );
  }
}
