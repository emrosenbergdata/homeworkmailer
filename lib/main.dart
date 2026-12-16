import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'data/app_database.dart';
import 'data/image_store.dart';
import 'data/photo_cleanup.dart';
import 'imaging/page_analyzer.dart';
import 'email/gmail_provider.dart';
import 'email/google_config.dart';
import 'services/mail_domain.dart';
import 'services/services.dart';
import 'services/sharing.dart';
import 'services/speech.dart';
import 'services/storage_space.dart';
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
    check: backgroundChecker(imaging),
    share: shareWithPhone,
    exportFolder: appExportFolder,
    storageSpace: readStorageSpace,
    checkDomain: checkMailDomain,
    imaging: imaging,
  );

  // Photos of sent assignments past the student's keeping time. In the
  // background: the app opens straight away.
  unawaited(
    PhotoCleanup(state.submissions, services.images)
        .run(state.photoKeeping)
        .then((_) => state.reloadSubmissions(), onError: (Object _) {}),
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
