import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Placeholder until Gmail connection is built (later milestone).
class EmailAccountScreen extends StatelessWidget {
  const EmailAccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Student Email Account')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(kGap),
          children: [
            Card(
              child: ListTile(
                leading: Icon(Icons.link_off, color: colors.error),
                title: const Text('Not connected'),
                subtitle: const Text('Connecting Gmail is coming soon.'),
              ),
            ),
            const SizedBox(height: kGap),
            const Text(
              'Assignments will be sent from the student’s own Gmail '
              'account. A parent’s account is never used as the sender.',
            ),
            const SizedBox(height: kGap),
            const Text(
              'You’ll sign in through Google’s own sign-in screen. '
              'HomeworkMailer never asks for or stores the Gmail password, and '
              'it only asks for permission to send email.',
            ),
          ],
        ),
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('About & Help')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(kGap),
          children: [
            Text('HomeworkMailer', style: textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Text(
              'Photograph finished homework, check that every page is there, '
              'and email it to the teacher with one tap.',
            ),
            const SizedBox(height: kGap),
            Text('Privacy', style: textTheme.titleMedium),
            const SizedBox(height: 4),
            const Text(
              'Everything stays on this phone: names, classes, email '
              'addresses and photos. Photos are only sent to the people on '
              'the assignment email. There are no ads or tracking.',
            ),
          ],
        ),
      ),
    );
  }
}
