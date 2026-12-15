import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/email_address.dart';
import '../../email/email_provider.dart';
import '../../services/services.dart';
import '../../state/app_state.dart';
import '../theme.dart';
import '../widgets/dialogs.dart';

/// Connects the student's own account (spec §2.2): Google's sign-in, then
/// checks that it isn't a parent's CC address and that the student confirms
/// it's their own. Returns true if an account was connected.
///
/// [pendingCcAddresses]: CC addresses typed in the setup wizard but not
/// saved yet.
Future<bool> connectEmailAccount(
  BuildContext context, {
  List<String> pendingCcAddresses = const [],
}) async {
  final provider = context.read<Services>().email;
  final state = context.read<AppState>();
  final messenger = ScaffoldMessenger.of(context);

  final EmailAccount account;
  try {
    account = await provider.connect();
  } on EmailAuthException catch (e) {
    if (!context.mounted) return false;
    if (e.failure == EmailAuthFailure.canceled) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } else {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Couldn’t connect'),
          content: Text(e.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
    return false;
  }
  if (!context.mounted) return false;

  if (state.isCcAddress(account.email) ||
      pendingCcAddresses.any(
        (e) => EmailAddress.normalize(e) == account.email,
      )) {
    await provider.disconnect(account);
    if (!context.mounted) return false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('That’s a CC address'),
        content: Text(
          '${account.email} is set up to receive copies (usually a parent). '
          'Assignments must be sent from the student’s own account. Please '
          'choose the student’s account instead.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return false;
  }

  final confirmed = await confirmAction(
    context,
    title: 'Send from this account?',
    message:
        'Assignments will be sent from:\n\n${account.email}\n\n'
        'This must be the student’s own email account, not a parent’s.',
    confirmLabel: 'Yes, it’s the student’s',
  );
  if (!confirmed) {
    await provider.disconnect(account);
    return false;
  }
  await state.setEmailAccount(account);
  messenger.showSnackBar(
    SnackBar(content: Text('Connected. Sending from ${account.email}.')),
  );
  return true;
}

enum _Status { checking, ready, needsReconnect, unknown }

/// Shows the connected sender account with check, reconnect, change and
/// disconnect controls (spec §2.2).
class EmailAccountScreen extends StatefulWidget {
  const EmailAccountScreen({super.key});

  @override
  State<EmailAccountScreen> createState() => _EmailAccountScreenState();
}

class _EmailAccountScreenState extends State<EmailAccountScreen> {
  _Status _status = _Status.checking;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final account = context.read<AppState>().emailAccount;
    if (account == null) return;
    setState(() => _status = _Status.checking);
    _Status status;
    try {
      status = await context.read<Services>().email.canSend(account)
          ? _Status.ready
          : _Status.needsReconnect;
    } on Object {
      status = _Status.unknown;
    }
    if (mounted) setState(() => _status = status);
  }

  Future<void> _connect() async {
    setState(() => _busy = true);
    final connected = await connectEmailAccount(context);
    if (!mounted) return;
    setState(() => _busy = false);
    if (connected) await _check();
  }

  Future<void> _disconnect(EmailAccount account) async {
    final ok = await confirmAction(
      context,
      title: 'Disconnect ${account.email}?',
      message:
          'HomeworkMailer will no longer be able to send from this account. '
          'Assignments and photos stay on the phone.',
      confirmLabel: 'Disconnect',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final state = context.read<AppState>();
    await context.read<Services>().email.disconnect(account);
    await state.forgetEmailAccount();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<AppState>().emailAccount;
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Student Email Account')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(kGap),
          children: [
            if (account == null) ...[
              Card(
                child: ListTile(
                  leading: Icon(Icons.link_off, color: colors.error),
                  title: const Text('Not connected'),
                  subtitle: const Text(
                    'Connect the student’s Gmail to send assignments.',
                  ),
                ),
              ),
              const SizedBox(height: kGap),
              FilledButton.icon(
                onPressed: _busy ? null : _connect,
                icon: const Icon(Icons.login),
                label: const Text('Connect Gmail'),
              ),
            ] else ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(kGap),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sending from (${account.provider.label})',
                        style: textTheme.labelLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(account.email, style: textTheme.titleLarge),
                      if (account.displayName != null)
                        Text(account.displayName!),
                      const SizedBox(height: 12),
                      _StatusLine(status: _status),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: kGap),
              if (_status == _Status.needsReconnect)
                FilledButton.icon(
                  onPressed: _busy ? null : _connect,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reconnect'),
                )
              else
                OutlinedButton.icon(
                  onPressed: _busy || _status == _Status.checking
                      ? null
                      : _check,
                  icon: const Icon(Icons.wifi_tethering),
                  label: const Text('Check connection'),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : _connect,
                icon: const Icon(Icons.swap_horiz),
                label: const Text('Use a different account'),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: colors.error),
                onPressed: _busy ? null : () => _disconnect(account),
                icon: const Icon(Icons.link_off),
                label: const Text('Disconnect'),
              ),
            ],
            const SizedBox(height: kGap * 1.5),
            const ConnectEmailExplanation(),
          ],
        ),
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status});

  final _Status status;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (icon, color, text) = switch (status) {
      _Status.checking => (Icons.hourglass_empty, null, 'Checking…'),
      _Status.ready => (Icons.check_circle, colors.primary, 'Ready to send'),
      _Status.needsReconnect => (
        Icons.error_outline,
        colors.error,
        'Permission expired or was removed. Tap Reconnect.',
      ),
      _Status.unknown => (
        Icons.cloud_off,
        null,
        'Couldn’t check right now (no internet?).',
      ),
    };
    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
      ],
    );
  }
}

/// What connecting means, shown on the account screen and in setup.
class ConnectEmailExplanation extends StatelessWidget {
  const ConnectEmailExplanation({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('About connecting', style: textTheme.titleSmall),
        const SizedBox(height: 6),
        const Text(
          '•  Assignments are sent from the student’s own Gmail. A parent’s '
          'account is never used as the sender; parents can be CC’d.',
        ),
        const Text(
          '•  You sign in on Google’s own screen. HomeworkMailer never sees '
          'or stores the password.',
        ),
        const Text(
          '•  HomeworkMailer only asks to send email. It can’t read, change '
          'or delete any mail.',
        ),
        const Text(
          '•  Google may say the app isn’t verified yet. That’s expected '
          'while HomeworkMailer is being tested; tap “Continue” to go on.',
        ),
        const Text(
          '•  You can remove access any time here, or at '
          'myaccount.google.com → Security → Third-party apps.',
        ),
      ],
    );
  }
}
