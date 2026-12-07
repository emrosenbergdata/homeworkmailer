import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/dialogs.dart';
import '../widgets/email_fields.dart';

class GlobalCcScreen extends StatelessWidget {
  const GlobalCcScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Default CC Recipients')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(kGap),
          children: [
            const Text(
              'These people get a copy of every assignment, such as parents '
              'or guardians. Turn one off to stop copying them without '
              'deleting the address.',
            ),
            const SizedBox(height: kGap),
            // Kept above the list so its position (and typed text) stays put
            // when addresses are added or removed.
            EmailAddField(
              label: 'Add a CC email',
              onAdd: (email) async {
                if (state.hasGlobalCc(email)) {
                  return 'That address is already in the list.';
                }
                await state.addGlobalCc(email);
                return null;
              },
            ),
            const SizedBox(height: kGap),
            if (state.globalCc.isEmpty)
              const Text('No default CC recipients yet.'),
            for (final recipient in state.globalCc)
              Card(
                child: SwitchListTile(
                  title: Text(recipient.email),
                  subtitle: Text(
                    recipient.enabled ? 'Copied on every assignment' : 'Off',
                  ),
                  value: recipient.enabled,
                  onChanged: (enabled) => state.setGlobalCcEnabled(
                    recipient.id!,
                    enabled: enabled,
                  ),
                  secondary: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Remove ${recipient.email}',
                    onPressed: () async {
                      final ok = await confirmAction(
                        context,
                        title: 'Remove ${recipient.email}?',
                        message: 'They will no longer be copied on '
                            'assignments.',
                        confirmLabel: 'Remove',
                        destructive: true,
                      );
                      if (ok) await state.deleteGlobalCc(recipient.id!);
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
