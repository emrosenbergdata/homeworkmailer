import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/email_typos.dart';
import '../../services/mail_domain.dart';
import '../../services/services.dart';

/// Checks a well-formed address before it's saved (spec §7.3): offers a
/// fix for a likely typo ("gmial.com" → "gmail.com"), then checks that its
/// domain can receive email.
///
/// Returns the address to save (possibly the suggested one), or null if it
/// shouldn't be saved: the student went back to fix it, or the domain
/// can't receive email. If the domain can't be checked (offline, older
/// phone), the address is accepted.
Future<String?> checkEmailBeforeSaving(
  BuildContext context,
  String email,
) async {
  var address = email.trim();
  final services = context.read<Services>();

  final suggestion = suggestEmailFix(address);
  if (suggestion != null) {
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Did you mean…'),
        content: Text(suggestion, style: const TextStyle(fontSize: 18)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, address),
            child: const Text('No, keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, suggestion),
            child: const Text('Yes, fix it'),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return null;
    address = choice;
  }

  final domain = address.substring(address.lastIndexOf('@') + 1);
  final result = await services.checkDomain(domain);
  if (result != DomainCheck.noMail) return address;
  if (!context.mounted) return null;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Check the address'),
      content: Text(
        '“$domain” can’t receive email, so nothing sent to $address would '
        'arrive. Check the spelling of the part after the @.',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('OK'),
        ),
      ],
    ),
  );
  return null;
}
