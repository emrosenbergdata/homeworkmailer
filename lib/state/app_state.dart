import 'package:flutter/foundation.dart';

import '../data/app_database.dart';
import '../data/models.dart';
import '../data/repositories.dart';
import '../data/submission_models.dart';
import '../data/submission_repository.dart';
import '../domain/email_address.dart';
import '../domain/photo_keeping.dart';
import '../domain/recipients.dart';
import '../email/email_provider.dart';
import '../services/speech.dart';

/// Something that must be fixed before an assignment can be sent.
enum SetupIssue {
  profile('Add the student’s name.'),
  emailAccount('Connect the student’s Gmail account.'),
  teacherEmail('Add a class with a teacher email address.');

  const SetupIssue(this.message);

  final String message;
}

/// App-wide state for setup data. Screens read it with Provider and call its
/// methods to make changes; every change is saved to the database first.
class AppState extends ChangeNotifier {
  AppState(AppDatabase database)
    : _profiles = ProfileRepository(database.db),
      _classes = ClassRepository(database.db),
      _globalCc = GlobalCcRepository(database.db),
      _settings = SettingsRepository(database.db),
      _emailAccounts = EmailAccountRepository(database.db),
      submissions = SubmissionRepository(database.db);

  static const _setupCompletedKey = 'setup_completed';
  static const _voiceEnabledKey = 'voice_enabled';
  static const _speechRateKey = 'speech_rate';
  static const _speechVoiceKey = 'speech_voice';
  static const _photoKeepingKey = 'photo_keeping';

  final ProfileRepository _profiles;
  final ClassRepository _classes;
  final GlobalCcRepository _globalCc;
  final SettingsRepository _settings;
  final EmailAccountRepository _emailAccounts;
  final SubmissionRepository submissions;

  StudentProfile? _profile;
  List<SchoolClass> _classList = const [];
  List<GlobalCcRecipient> _globalCcList = const [];
  List<Submission> _unsent = const [];
  bool _setupCompleted = false;
  EmailAccount? _emailAccount;
  bool _voiceEnabled = true;
  double _speechRate = 0.5;
  SpeechVoice? _speechVoice;
  PhotoKeeping _photoKeeping = PhotoKeeping.standard;

  /// Assignments started but not sent yet, newest first.
  List<Submission> get unsentSubmissions => _unsent;
  bool get voiceEnabled => _voiceEnabled;
  double get speechRate => _speechRate;

  /// Null means the phone's default voice.
  SpeechVoice? get speechVoice => _speechVoice;
  PhotoKeeping get photoKeeping => _photoKeeping;

  SchoolClass? classById(int? id) {
    for (final c in _classList) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Default CC addresses for [schoolClass]: enabled global ones plus the
  /// class's own, without duplicates or teachers.
  List<String> defaultCcFor(SchoolClass schoolClass) => buildRecipients(
    primaryTeacher: schoolClass.teacherEmail ?? '',
    additionalTo: schoolClass.additionalTeacherEmails,
    globalCc: [
      for (final r in _globalCcList)
        if (r.enabled) r.email,
    ],
    classCc: schoolClass.ccEmails,
  ).cc;

  /// Final To and CC for an assignment, including its one-off CC changes.
  EmailRecipients recipientsFor(Submission submission) {
    final schoolClass = classById(submission.classId);
    if (schoolClass == null) return const EmailRecipients(to: [], cc: []);
    final removed = submission.removedCc.toSet();
    return buildRecipients(
      primaryTeacher: schoolClass.teacherEmail ?? '',
      additionalTo: schoolClass.additionalTeacherEmails,
      globalCc: defaultCcFor(schoolClass)
          .where((e) => !removed.contains(EmailAddress.normalize(e))),
      extraCc: submission.extraCc,
    );
  }

  StudentProfile? get profile => _profile;
  List<SchoolClass> get classes => _classList;
  List<SchoolClass> get activeClasses =>
      _classList.where((c) => c.active).toList();
  List<SchoolClass> get archivedClasses =>
      _classList.where((c) => !c.active).toList();
  List<GlobalCcRecipient> get globalCc => _globalCcList;
  bool get setupCompleted => _setupCompleted;

  /// The student's own connected sender account, if any.
  EmailAccount? get emailAccount => _emailAccount;
  bool get emailAccountConnected => _emailAccount != null;

  List<SetupIssue> get setupIssues => [
    if (_profile == null) SetupIssue.profile,
    if (!emailAccountConnected) SetupIssue.emailAccount,
    if (!activeClasses.any((c) => c.hasValidTeacherEmail))
      SetupIssue.teacherEmail,
  ];

  Future<void> load() async {
    _profile = await _profiles.load();
    _classList = await _classes.list();
    _globalCcList = await _globalCc.list();
    _setupCompleted = await _settings.get(_setupCompletedKey) == 'true';
    _emailAccount = await _emailAccounts.load();
    _voiceEnabled = await _settings.get(_voiceEnabledKey) != 'false';
    _speechRate =
        double.tryParse(await _settings.get(_speechRateKey) ?? '') ?? 0.5;
    _photoKeeping = PhotoKeeping.parse(await _settings.get(_photoKeepingKey));
    final savedVoice = await _settings.get(_speechVoiceKey);
    _speechVoice = savedVoice == null
        ? SpeechVoice.preferred
        : SpeechVoice.parse(savedVoice);
    await submissions.recoverInterruptedSends();
    _unsent = await submissions.listUnsent();
    notifyListeners();
  }

  Future<void> reloadSubmissions() async {
    _unsent = await submissions.listUnsent();
    notifyListeners();
  }

  // Voice

  Future<void> setVoiceEnabled(bool enabled) async {
    await _settings.set(_voiceEnabledKey, '$enabled');
    _voiceEnabled = enabled;
    notifyListeners();
  }

  Future<void> setSpeechRate(double rate) async {
    await _settings.set(_speechRateKey, '$rate');
    _speechRate = rate;
    notifyListeners();
  }

  /// [voice] null goes back to the phone's default voice.
  Future<void> setSpeechVoice(SpeechVoice? voice) async {
    // "phone" (not empty) records that the student chose the phone's voice,
    // so the app's preferred voice doesn't come back.
    await _settings.set(_speechVoiceKey, voice?.saved ?? 'phone');
    _speechVoice = voice;
    notifyListeners();
  }

  // Photo keeping

  /// Saves the choice. Deleting photos that are now due is up to the
  /// caller (after asking the student).
  Future<void> setPhotoKeeping(PhotoKeeping keeping) async {
    await _settings.set(_photoKeepingKey, keeping.name);
    _photoKeeping = keeping;
    notifyListeners();
  }

  // Sender account

  Future<void> setEmailAccount(EmailAccount account) async {
    await _emailAccounts.save(account);
    _emailAccount = account;
    notifyListeners();
  }

  Future<void> forgetEmailAccount() async {
    await _emailAccounts.clear();
    _emailAccount = null;
    notifyListeners();
  }

  /// True if [email] is one of the CC addresses (usually a parent), which
  /// must never be used as the sender (spec §2.2).
  bool isCcAddress(String email) {
    final key = EmailAddress.normalize(email);
    return _globalCcList.any((r) => EmailAddress.normalize(r.email) == key) ||
        _classList.any(
          (c) => c.ccEmails.any((e) => EmailAddress.normalize(e) == key),
        );
  }

  Future<void> completeSetup() async {
    await _settings.set(_setupCompletedKey, 'true');
    _setupCompleted = true;
    notifyListeners();
  }

  // Profile

  Future<void> saveProfile(StudentProfile profile) async {
    await _profiles.save(profile);
    _profile = await _profiles.load();
    notifyListeners();
  }

  // Classes

  /// True if another class already uses [name] (ignoring capitalization).
  bool isDuplicateClassName(String name, {int? exceptId}) {
    final key = name.trim().toLowerCase();
    return _classList.any(
      (c) => c.id != exceptId && c.subjectName.trim().toLowerCase() == key,
    );
  }

  Future<void> saveClass(SchoolClass schoolClass) async {
    await _classes.save(schoolClass);
    await _reloadClasses();
  }

  Future<void> setClassActive(int id, {required bool active}) async {
    await _classes.setActive(id, active: active);
    await _reloadClasses();
  }

  Future<void> deleteClass(int id) async {
    await _classes.delete(id);
    await _reloadClasses();
    await reloadSubmissions(); // unsent assignments lose their class link
  }

  /// Moves an active class from [oldIndex] to [newIndex] within the active
  /// list. Archived classes keep their place after the active ones.
  Future<void> reorderActiveClasses(int oldIndex, int newIndex) async {
    final active = activeClasses;
    final moved = active.removeAt(oldIndex);
    active.insert(newIndex, moved);
    final archived = archivedClasses;

    // Update the screen immediately so the drag doesn't snap back.
    _classList = [
      for (var i = 0; i < active.length; i++) active[i].copyWith(sortOrder: i),
      ...archived,
    ];
    notifyListeners();

    await _classes.reorder([
      ...active.map((c) => c.id!),
      ...archived.map((c) => c.id!),
    ]);
    await _reloadClasses();
  }

  Future<void> _reloadClasses() async {
    _classList = await _classes.list();
    notifyListeners();
  }

  // Default CC recipients

  bool hasGlobalCc(String email) {
    final key = EmailAddress.normalize(email);
    return _globalCcList.any((r) => EmailAddress.normalize(r.email) == key);
  }

  Future<void> addGlobalCc(String email) async {
    await _globalCc.add(email);
    await _reloadGlobalCc();
  }

  Future<void> setGlobalCcEnabled(int id, {required bool enabled}) async {
    await _globalCc.setEnabled(id, enabled: enabled);
    await _reloadGlobalCc();
  }

  Future<void> deleteGlobalCc(int id) async {
    await _globalCc.delete(id);
    await _reloadGlobalCc();
  }

  Future<void> _reloadGlobalCc() async {
    _globalCcList = await _globalCc.list();
    notifyListeners();
  }
}
