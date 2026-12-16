import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Opens the local SQLite database and applies versioned migrations
/// (spec §9: schema changes must never destroy settings or history).
///
/// To change the schema: bump [schemaVersion] and add a new entry to
/// [_migrations]. Never edit a migration that has already shipped.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static const int schemaVersion = 8;
  static const String fileName = 'homeworkmailer.db';

  static Future<AppDatabase> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await dbFactory.getDatabasesPath(), fileName);
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) => _migrate(db, 0, version),
        onUpgrade: (db, from, to) => _migrate(db, from, to),
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _migrate(Database db, int from, int to) async {
    for (var version = from + 1; version <= to; version++) {
      for (final statement in _migrations[version]!) {
        await db.execute(statement);
      }
    }
  }

  Future<void> close() => db.close();
}

const Map<int, List<String>> _migrations = {
  1: [
    '''
    CREATE TABLE student_profile (
      id INTEGER PRIMARY KEY CHECK (id = 1),
      first_name TEXT NOT NULL,
      last_name TEXT NOT NULL,
      school_name TEXT,
      grade TEXT,
      updated_at TEXT NOT NULL
    )''',
    '''
    CREATE TABLE classes (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      subject_name TEXT NOT NULL,
      teacher_name TEXT,
      teacher_email TEXT,
      active INTEGER NOT NULL DEFAULT 1,
      sort_order INTEGER NOT NULL DEFAULT 0,
      created_at TEXT NOT NULL
    )''',
    '''
    CREATE TABLE class_recipients (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      class_id INTEGER NOT NULL REFERENCES classes(id) ON DELETE CASCADE,
      email TEXT NOT NULL,
      role TEXT NOT NULL CHECK (role IN ('to', 'cc')),
      sort_order INTEGER NOT NULL DEFAULT 0
    )''',
    'CREATE INDEX idx_class_recipients_class ON class_recipients(class_id)',
    '''
    CREATE TABLE global_cc (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      email TEXT NOT NULL,
      enabled INTEGER NOT NULL DEFAULT 1,
      sort_order INTEGER NOT NULL DEFAULT 0
    )''',
    '''
    CREATE TABLE app_settings (
      key TEXT PRIMARY KEY,
      value TEXT
    )''',
  ],
  // Assignments and their photographed pages. class_name is a snapshot so
  // history survives the class being renamed or deleted.
  2: [
    '''
    CREATE TABLE submissions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      class_id INTEGER REFERENCES classes(id) ON DELETE SET NULL,
      class_name TEXT NOT NULL,
      assignment_name TEXT NOT NULL,
      expected_pages INTEGER NOT NULL CHECK (expected_pages > 0),
      status TEXT NOT NULL,
      extra_cc TEXT NOT NULL DEFAULT '[]',
      removed_cc TEXT NOT NULL DEFAULT '[]',
      confirmed_duplicates TEXT NOT NULL DEFAULT '[]',
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      sent_at TEXT,
      provider_message_id TEXT
    )''',
    '''
    CREATE TABLE submission_pages (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      submission_id INTEGER NOT NULL
        REFERENCES submissions(id) ON DELETE CASCADE,
      page_number INTEGER NOT NULL,
      original_path TEXT NOT NULL,
      processed_path TEXT,
      width INTEGER,
      height INTEGER,
      blur_score REAL,
      brightness REAL,
      contrast REAL,
      quality_issues TEXT NOT NULL DEFAULT '[]',
      quality_acknowledged INTEGER NOT NULL DEFAULT 0,
      phash TEXT,
      dhash TEXT,
      created_at TEXT NOT NULL
    )''',
    'CREATE INDEX idx_pages_submission '
        'ON submission_pages(submission_id, page_number)',
  ],
  // Duplicate detection now compares distinctive points on the page
  // (lib/imaging/features.dart). The old phash/dhash columns are no longer
  // written.
  3: ['ALTER TABLE submission_pages ADD COLUMN features BLOB'],
  // The student's connected sender account (spec §15.1). No password or
  // token is stored: Google Play services / the iOS Keychain keep those.
  // Submissions get the details needed for sending and history.
  4: [
    '''
    CREATE TABLE email_accounts (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      provider TEXT NOT NULL,
      email TEXT NOT NULL,
      provider_account_id TEXT,
      display_name TEXT,
      connected_at TEXT NOT NULL
    )''',
    'ALTER TABLE submissions ADD COLUMN sender_email TEXT',
    'ALTER TABLE submissions ADD COLUMN to_recipients TEXT',
    'ALTER TABLE submissions ADD COLUMN cc_recipients TEXT',
    'ALTER TABLE submissions ADD COLUMN send_attempts INTEGER NOT NULL '
        'DEFAULT 0',
    'ALTER TABLE submissions ADD COLUMN last_error TEXT',
    'ALTER TABLE submissions ADD COLUMN rfc_message_id TEXT',
  ],
  // Every time Gmail accepted an assignment, including resends to a teacher
  // who lost it. "resending" guards against two resends at once.
  5: [
    '''
    CREATE TABLE send_log (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      submission_id INTEGER NOT NULL
        REFERENCES submissions(id) ON DELETE CASCADE,
      sent_at TEXT NOT NULL,
      provider_message_id TEXT,
      to_recipients TEXT,
      cc_recipients TEXT,
      is_resend INTEGER NOT NULL DEFAULT 0
    )''',
    'CREATE INDEX idx_send_log_submission ON send_log(submission_id)',
    '''
    INSERT INTO send_log (submission_id, sent_at, provider_message_id,
                          to_recipients, cc_recipients, is_resend)
    SELECT id, sent_at, provider_message_id, to_recipients, cc_recipients, 0
    FROM submissions WHERE status = 'sent' AND sent_at IS NOT NULL''',
    'ALTER TABLE submissions ADD COLUMN resending INTEGER NOT NULL DEFAULT 0',
  ],
  // Cropped and straightened pages: processed_path (already there) is the
  // derived copy; the original photo is never changed.
  6: [
    'ALTER TABLE submission_pages ADD COLUMN page_find TEXT',
    'ALTER TABLE submission_pages ADD COLUMN page_corners TEXT',
    'ALTER TABLE submission_pages ADD COLUMN quarter_turns INTEGER NOT NULL '
        'DEFAULT 0',
    'ALTER TABLE submission_pages ADD COLUMN use_original INTEGER NOT NULL '
        'DEFAULT 0',
  ],
  // Photo keeping (spec §8.1): when a sent assignment's photos were
  // deleted. The assignment and its history stay.
  7: ['ALTER TABLE submissions ADD COLUMN photos_deleted_at TEXT'],
  // The student set the page's corners by hand, so it isn't flagged as
  // possibly cut off.
  8: [
    'ALTER TABLE submission_pages ADD COLUMN cropped_by_hand INTEGER NOT NULL '
        'DEFAULT 0',
  ],
};
