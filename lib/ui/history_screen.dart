import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/submission_models.dart';
import '../state/app_state.dart';
import 'theme.dart';

/// Sent assignments, newest first (spec §8).
class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.read<AppState>().submissions;
    return Scaffold(
      appBar: AppBar(title: const Text('Sent Assignments')),
      body: SafeArea(
        child: FutureBuilder<List<Submission>>(
          future: repo.listSent(),
          builder: (context, snapshot) {
            final sent = snapshot.data;
            if (sent == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (sent.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(kGap),
                child: Text('Nothing has been sent yet.'),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(kGap),
              children: [
                for (final s in sent)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.mark_email_read_outlined),
                      title: Text('${s.className} – ${s.assignmentName}'),
                      subtitle: Text(
                        '${formatWhen(context, s.sentAt)} · '
                        '${s.pageCount} ${s.pageCount == 1 ? 'page' : 'pages'}',
                      ),
                      onTap: () => _showDetails(context, s),
                    ),
                  ),
                const SizedBox(height: kGap),
                Text(
                  'This is a record of what HomeworkMailer handed to Gmail. '
                  'It doesn’t show whether the teacher received or read an '
                  'email.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _showDetails(BuildContext context, Submission s) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${s.className} – ${s.assignmentName}'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _Detail('Sent', formatWhen(context, s.sentAt)),
              _Detail('From', s.senderEmail ?? '–'),
              _Detail('To', s.toRecipients.join(', ')),
              _Detail(
                'CC',
                s.ccRecipients.isEmpty ? 'No one' : s.ccRecipients.join(', '),
              ),
              _Detail('Pages', '${s.pageCount} of ${s.expectedPages}'),
              _Detail(
                'Gmail message id',
                s.providerMessageId ?? 'None (marked as sent by the student)',
              ),
              const SizedBox(height: 8),
              const Text(
                'Gmail accepted this message for sending. That doesn’t '
                'confirm the teacher received or read it.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

/// Local date and time, e.g. "Dec 15, 2026, 3:45 PM".
String formatWhen(BuildContext context, DateTime? when) {
  if (when == null) return '–';
  final local = when.toLocal();
  final l = MaterialLocalizations.of(context);
  return '${l.formatMediumDate(local)}, '
      '${l.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

class _Detail extends StatelessWidget {
  const _Detail(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label: ',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          TextSpan(text: value),
        ],
      ),
    ),
  );
}
