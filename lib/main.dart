import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'data/app_database.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final database = await AppDatabase.open();
  final state = AppState(database);
  await state.load();
  runApp(
    ChangeNotifierProvider.value(
      value: state,
      child: const HomeworkMailerApp(),
    ),
  );
}
