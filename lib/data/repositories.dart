import 'package:sqflite/sqflite.dart';

import '../email/email_provider.dart';
import 'models.dart';

String _now() => DateTime.now().toUtc().toIso8601String();

class ProfileRepository {
  ProfileRepository(this._db);

  final Database _db;

  Future<StudentProfile?> load() async {
    final rows = await _db.query(
      'student_profile',
      where: 'id = ?',
      whereArgs: [1],
    );
    return rows.isEmpty ? null : StudentProfile.fromRow(rows.first);
  }

  Future<void> save(StudentProfile profile) async {
    await _db.insert('student_profile', {
      'id': 1,
      ...profile.toRow(),
      'updated_at': _now(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

class ClassRepository {
  ClassRepository(this._db);

  final Database _db;

  Future<List<SchoolClass>> list() async {
    final classRows = await _db.query('classes', orderBy: 'sort_order, id');
    final recipientRows = await _db.query(
      'class_recipients',
      orderBy: 'sort_order, id',
    );

    final toByClass = <int, List<String>>{};
    final ccByClass = <int, List<String>>{};
    for (final row in recipientRows) {
      final target = row['role'] == 'to' ? toByClass : ccByClass;
      target
          .putIfAbsent(row['class_id']! as int, () => [])
          .add(row['email']! as String);
    }

    return [
      for (final row in classRows)
        SchoolClass(
          id: row['id']! as int,
          subjectName: row['subject_name']! as String,
          teacherName: row['teacher_name'] as String?,
          teacherEmail: row['teacher_email'] as String?,
          additionalTeacherEmails: toByClass[row['id']] ?? const [],
          ccEmails: ccByClass[row['id']] ?? const [],
          active: row['active'] == 1,
          sortOrder: row['sort_order']! as int,
        ),
    ];
  }

  /// Inserts a new class (when `id` is null) or updates an existing one,
  /// replacing its extra-teacher and CC addresses. Returns the class id.
  Future<int> save(SchoolClass schoolClass) {
    return _db.transaction((txn) async {
      final row = <String, Object?>{
        'subject_name': schoolClass.subjectName.trim(),
        'teacher_name': cleanOptional(schoolClass.teacherName),
        'teacher_email': cleanOptional(schoolClass.teacherEmail),
        'active': schoolClass.active ? 1 : 0,
      };

      final int id;
      if (schoolClass.id == null) {
        final next = await txn.rawQuery(
          'SELECT COALESCE(MAX(sort_order), -1) + 1 AS next FROM classes',
        );
        id = await txn.insert('classes', {
          ...row,
          'sort_order': next.first['next'],
          'created_at': _now(),
        });
      } else {
        id = schoolClass.id!;
        await txn.update('classes', row, where: 'id = ?', whereArgs: [id]);
      }

      await txn.delete(
        'class_recipients',
        where: 'class_id = ?',
        whereArgs: [id],
      );
      var order = 0;
      for (final email in schoolClass.additionalTeacherEmails) {
        await txn.insert('class_recipients', {
          'class_id': id,
          'email': email.trim(),
          'role': 'to',
          'sort_order': order++,
        });
      }
      for (final email in schoolClass.ccEmails) {
        await txn.insert('class_recipients', {
          'class_id': id,
          'email': email.trim(),
          'role': 'cc',
          'sort_order': order++,
        });
      }
      return id;
    });
  }

  Future<void> setActive(int id, {required bool active}) async {
    await _db.update(
      'classes',
      {'active': active ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> delete(int id) async {
    await _db.delete('classes', where: 'id = ?', whereArgs: [id]);
  }

  /// Stores [orderedIds] as the new display order.
  Future<void> reorder(List<int> orderedIds) async {
    final batch = _db.batch();
    for (var i = 0; i < orderedIds.length; i++) {
      batch.update(
        'classes',
        {'sort_order': i},
        where: 'id = ?',
        whereArgs: [orderedIds[i]],
      );
    }
    await batch.commit(noResult: true);
  }
}

class GlobalCcRepository {
  GlobalCcRepository(this._db);

  final Database _db;

  Future<List<GlobalCcRecipient>> list() async {
    final rows = await _db.query('global_cc', orderBy: 'sort_order, id');
    return rows.map(GlobalCcRecipient.fromRow).toList();
  }

  Future<int> add(String email) async {
    final next = await _db.rawQuery(
      'SELECT COALESCE(MAX(sort_order), -1) + 1 AS next FROM global_cc',
    );
    return _db.insert('global_cc', {
      'email': email.trim(),
      'enabled': 1,
      'sort_order': next.first['next'],
    });
  }

  Future<void> setEnabled(int id, {required bool enabled}) async {
    await _db.update(
      'global_cc',
      {'enabled': enabled ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> delete(int id) async {
    await _db.delete('global_cc', where: 'id = ?', whereArgs: [id]);
  }
}

/// Simple key/value app settings.
class SettingsRepository {
  SettingsRepository(this._db);

  final Database _db;

  Future<String?> get(String key) async {
    final rows = await _db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> set(String key, String? value) async {
    await _db.insert('app_settings', {
      'key': key,
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

/// The student's connected sender account; at most one at a time.
class EmailAccountRepository {
  EmailAccountRepository(this._db);

  final Database _db;

  Future<EmailAccount?> load() async {
    final rows = await _db.query(
      'email_accounts',
      orderBy: 'id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return EmailAccount(
      provider: EmailProviderType.values.byName(row['provider']! as String),
      email: row['email']! as String,
      providerAccountId: row['provider_account_id'] as String?,
      displayName: row['display_name'] as String?,
    );
  }

  /// Replaces any previously connected account.
  Future<void> save(EmailAccount account) => _db.transaction((txn) async {
    await txn.delete('email_accounts');
    await txn.insert('email_accounts', {
      'provider': account.provider.name,
      'email': account.email,
      'provider_account_id': account.providerAccountId,
      'display_name': account.displayName,
      'connected_at': _now(),
    });
  });

  Future<void> clear() => _db.delete('email_accounts');
}
