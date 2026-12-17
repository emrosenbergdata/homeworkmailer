import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// How the app works, in words a 6th grader can follow.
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
              'HomeworkMailer was built to help students who sometimes '
              'forget to turn in their assignments in class. Choose your '
              'class, enter the assignment name and number of pages, and '
              'take pictures of your homework. HomeworkMailer checks that '
              'all pages are there and easy to read, then emails the '
              'assignment to your teacher.',
            ),
            const SizedBox(height: 8),
            for (final section in _sections) _HelpSection(section),
          ],
        ),
      ),
    );
  }
}

class _Section {
  const _Section(this.icon, this.title, this.paragraphs, {this.steps});

  final IconData icon;
  final String title;
  final List<String> paragraphs;

  /// Numbered steps, shown after the paragraphs.
  final List<String>? steps;
}

const _sections = [
  _Section(
    Icons.checklist,
    'Getting ready',
    ['You only do this once. In Settings, add:'],
    steps: [
      'Your name, so your teacher knows who sent the homework.',
      'Your Gmail account. The homework is sent from your email, not from '
          'the app. The app never sees or saves your password.',
      'Your classes and each teacher’s email address.',
      'Anyone who should get a copy, like a parent (optional). They are '
          'added as “CC”.',
    ],
  ),
  _Section(
    Icons.photo_camera_outlined,
    'Sending homework',
    [],
    steps: [
      'On the home screen, tap “Submit an Assignment”.',
      'Choose the class, type the assignment name, and say how many pages '
          'it has.',
      'Take a photo of each page. Lay the page flat on a dark table, in '
          'good light, and fit the whole page on the screen. On a white '
          'table the app can’t see the page’s edges.',
      'The app checks each photo. If a photo is blurry, too dark, cut off '
          'at the edge, or looks like a page you already took, it tells you '
          'out loud and on the screen.',
      'On the Review screen, look at your pages. You can retake a page, '
          'crop it, turn it, or move it up or down. Picked the wrong class '
          'or made a typo in the name? Tap the class and name at the top to fix '
          'them.',
      'Tap “Submit Assignment”. Done!',
    ],
  ),
  _Section(Icons.content_copy_outlined, 'Repeat pages', [
    'If two photos look the same, the app says something like “Page 3 '
        'may be a repeat of page 1.” This helps you catch it when you '
        'took the same page twice by mistake.',
    'Tap “Take page 3 again” to replace it. If page 3 really is a '
        'different page, tap “Keep page 3 – not a repeat”. The app won’t '
        'ask about those pages again.',
  ]),
  _Section(Icons.crop, 'Cropping', [
    'The app tries to find the page in your photo. It cuts away the '
        'table around it and straightens the page.',
    'If it got it wrong, tap the page on the Review screen to see it '
        'bigger, or tap the three dots (⋮) next to it. '
        'Choose “Crop” to move the corners yourself, “Turn right” to '
        'rotate it, or “Use photo as taken”. Your first photo is always '
        'kept, so you can change your mind.',
  ]),
  _Section(Icons.mark_email_read_outlined, 'After you send', [
    '“Sent” means Gmail accepted your email and is delivering it. It '
        'doesn’t mean your teacher has opened it or read it.',
    'If sending doesn’t work (for example, no internet), your homework '
        'is saved. It waits on the home screen under “Not sent yet” until '
        'you tap “Retry Sending”.',
    'Did your teacher lose it? Open “Sent Assignments”, tap the '
        'assignment, and tap “Send again”.',
    'Sent it to the wrong class? Open “Sent Assignments”, tap the '
        'assignment, and tap “Send to a different class”. Pick the right '
        'class, check the Review screen, and tap “Submit Assignment”. You '
        'don’t have to take the photos again.',
  ]),
  _Section(
    Icons.record_voice_over_outlined,
    'Changing the voice',
    [
      'The app reads its warnings out loud, so you hear them even when '
          'you’re looking at your homework.',
      'Go to Settings → Voice & Accessibility. There you can:',
    ],
    steps: [
      'Turn spoken warnings on or off.',
      'Pick a different voice. Tap a voice to hear it.',
      'Make the voice talk faster or slower.',
    ],
  ),
  _Section(
    Icons.ios_share,
    'Exporting (saving a copy)',
    [
      'Exporting makes a file you can keep, print, or send to a parent. '
          'Open “Sent Assignments” and tap “Export” at the top. (It’s also '
          'in Settings → Export.)',
      'There are three kinds of files:',
    ],
    steps: [
      'Spreadsheet (CSV): a list of your assignments. It shows the date, '
          'class, who they went to, and the number of pages. It opens in '
          'Google Sheets or Excel.',
      'Report to print (PDF): the same list as a neat page you can print.',
      'Photos (ZIP): the photos of the assignments you choose, in a folder '
          'for each one, with the pages in order.',
    ],
  ),
  _Section(Icons.ios_share, 'How exporting works', [
    'For the list, you can pick the dates and choose whether to include '
        'assignments that weren’t sent. Then tap the kind of file you '
        'want. Your phone’s Share screen opens. Choose where the file '
        'goes: save it to your Files or Google Drive, or send it in an '
        'email.',
    'The list never includes your photos or your Gmail password. It '
        'shows what the app sent, but it can’t prove your teacher read it.',
    'You can also export one assignment’s photos. Open it in “Sent '
        'Assignments” and tap “Export photos (ZIP)”.',
  ]),
  _Section(Icons.photo_library_outlined, 'Keeping your photos', [
    'After an assignment is sent, its photos stay on this phone for a '
        'while, in case your teacher loses the email and you need to send '
        'it again. Then the app deletes them to save space. The list of '
        'what you sent is never deleted.',
    'Go to Settings → Photo Storage to choose how long: 30 days, 90 days, '
        '1 year, or until you delete them yourself. You can also see how '
        'much space the photos use, and delete them.',
    'Photos of homework that wasn’t sent yet are never deleted '
        'automatically.',
  ]),
  _Section(Icons.lock_outline, 'Your privacy', [
    'Everything stays on this phone: your name, your classes, email '
        'addresses, and photos. Photos only go to the people on the '
        'assignment email, or wherever you choose to export them.',
    'Your photos are kept only on this phone. If the app is deleted or '
        'the phone is lost, they are gone. Export the ones you want to keep.',
    'There are no ads and no tracking.',
  ]),
];

class _HelpSection extends StatelessWidget {
  const _HelpSection(this.section);

  final _Section section;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final steps = section.steps;
    return Padding(
      padding: const EdgeInsets.only(top: kGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(section.icon, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(section.title, style: textTheme.titleMedium),
              ),
            ],
          ),
          for (final paragraph in section.paragraphs)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(paragraph),
            ),
          if (steps != null)
            for (final (i, step) in steps.indexed)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 24, child: Text('${i + 1}.')),
                    Expanded(child: Text(step)),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
