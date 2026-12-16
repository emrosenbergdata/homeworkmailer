import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'data/app_database.dart';
import 'data/image_store.dart';
import 'imaging/page_analyzer.dart';
import 'email/gmail_provider.dart';
import 'email/google_config.dart';
import 'services/services.dart';
import 'services/sharing.dart';
import 'services/speech.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final database = await AppDatabase.open();
  final state = AppState(database);
  await state.load();

  const imaging = ImagingConfig();
  final services = Services(
    images: await ImageStore.open(),
    speaker: TtsSpeaker(),
    analyze: backgroundAnalyzer(imaging),
    email: GmailProvider(webClientId: googleWebClientId),
    checkDuplicates: backgroundDuplicateChecker(imaging.duplicates),
    render: backgroundRenderer(imaging),
    share: shareWithPhone,
    exportFolder: appExportFolder,
    imaging: imaging,
  );

  runApp(
    MultiProvider(
      providers: [
        Provider<Services>.value(value: services),
        ChangeNotifierProvider<AppState>.value(value: state),
      ],
      child: const HomeworkMailerApp(),
    ),
  );
}
