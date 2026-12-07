import 'package:flutter/foundation.dart';

import '../data/app_database.dart';
import '../data/models.dart';
import '../data/repositories.dart';
import '../domain/email_address.dart';

/// Something that must be fixed before an assignment can be sent.
enum SetupIssue {
  profile('Add the student’s name.'),
  emailAccount('Connect the student’s Gmail account (coming in a later '
      'version).'),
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
        _settings = SettingsRepository(database.db);

  static const _setupCompletedKey = 'setup_completed';

  final ProfileRepository _profiles;
  final ClassRepository _classes;
  final GlobalCcRepository _globalCc;
  final SettingsRepository _settings;

  StudentProfile? _profile;
  List<SchoolClass> _classList = const [];
  List<GlobalCcRecipient> _globalCcList = const [];
  bool _setupCompleted = false;

  StudentProfile? get profile => _profile;
  List<SchoolClass> get classes => _classList;
  List<SchoolClass> get activeClasses =>
      _classList.where((c) => c.active).toList();
  List<SchoolClass> get archivedClasses =>
      _classList.where((c) => !c.active).toList();
  List<GlobalCcRecipient> get globalCc => _globalCcList;
  bool get setupCompleted => _setupCompleted;

  /// Gmail connection arrives in a later milestone.
  bool get emailAccountConnected => false;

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
    notifyListeners();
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
