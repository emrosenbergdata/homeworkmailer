import 'package:material_ui/material_ui.dart';

import '../theme.dart';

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
