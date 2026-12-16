import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../export_screen.dart';
import 'classes_screen.dart';
import 'global_cc_screen.dart';
import 'info_screens.dart';
import 'photo_storage_screen.dart';
import 'email_account_screen.dart';
import 'profile_screen.dart';
import 'voice_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static void _open(BuildContext context, Widget screen) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final activeCount = state.activeClasses.length;
    final ccCount = state.globalCc.where((r) => r.enabled).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Student Profile'),
              subtitle: Text(state.profile?.fullName ?? 'Not set up'),
              onTap: () => _open(context, const ProfileScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.alternate_email),
              title: const Text('Student Email Account'),
              subtitle: Text(state.emailAccount?.email ?? 'Not connected'),
              onTap: () => _open(context, const EmailAccountScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.school_outlined),
              title: const Text('Classes & Teachers'),
              subtitle: Text(
                activeCount == 1 ? '1 class' : '$activeCount classes',
              ),
              onTap: () => _open(context, const ClassesScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.group_outlined),
              title: const Text('Default CC Recipients'),
              subtitle: Text(
                ccCount == 0
                    ? 'None'
                    : ccCount == 1
                    ? '1 person'
                    : '$ccCount people',
              ),
              onTap: () => _open(context, const GlobalCcScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.record_voice_over_outlined),
              title: const Text('Voice & Accessibility'),
              subtitle: Text(
                state.voiceEnabled
                    ? 'Spoken warnings on'
                    : 'Spoken warnings off',
              ),
              onTap: () => _open(context, const VoiceScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Photo Storage'),
              subtitle: Text(
                state.photoKeeping.days == null
                    ? 'Photos kept until you delete them'
                    : 'Photos kept ${state.photoKeeping.label} after sending',
              ),
              onTap: () => _open(context, const PhotoStorageScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.ios_share),
              title: const Text('Export'),
              subtitle: const Text('Assignment list (CSV or PDF) and photos'),
              onTap: () => _open(context, const ExportScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.help_outline),
              title: const Text('About & Help'),
              onTap: () => _open(context, const AboutScreen()),
            ),
          ],
        ),
      ),
    );
  }
}
