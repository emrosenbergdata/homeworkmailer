import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'state/app_state.dart';
import 'ui/home_screen.dart';
import 'ui/setup_wizard.dart';
import 'ui/theme.dart';

class HomeworkMailerApp extends StatelessWidget {
  const HomeworkMailerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final setupCompleted = context.select<AppState, bool>(
      (state) => state.setupCompleted,
    );
    return MaterialApp(
      title: 'HomeworkMailer',
      theme: buildAppTheme(),
      home: setupCompleted ? const HomeScreen() : const SetupWizard(),
    );
  }
}
