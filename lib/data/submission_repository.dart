import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../imaging/page_analyzer.dart';
import '../imaging/quality.dart';
import 'submission_models.dart';

String _now() => DateTime.now().toUtc().toIso8601String();

List<String> _stringListOf(Object? json) => json is String
    ? (jsonDecode(json) as List).cast<String>()
    : const <String>[];

class SubmissionRepository {
  SubmissionRepository(this._db);

  final Database _db;

  static const _selectWithCount = '''
    SELECT s.*, (SELECT COUNT(*) FROM submission_pages p
                 WHERE p.submission_id = s.id) AS page_count,
                (SELECT COUNT(*) FROM send_log l
                 WHERE l.submission_id = s.id AND l.is_resend = 1)
                 AS resend_count,
                COALESCE((SELECT MAX(l.sent_at) FROM send_log l
                          WHERE l.submission_id = s.id), s.sent_at)
                 AS last_sent_at
    FROM submissions s''';

  Future<int> create({
    required int classId,
    required String className,
    required String assignmentName,
    required int expectedPages,
    List<String> extraCc = const [],
    List<String> removedCc = const [],
  }) {
    final now = _now();
    return _db.insert('submissions', {
      'class_id': classId,
      'class_name': className,
      'assignment_name': assignmentName.trim(),
      'expected_pages': expectedPages,
      'status': SubmissionStatus.draft.name,
      'extra_cc': jsonEncode(extraCc),
      'removed_cc': jsonEncode(removedCc),
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<Submission?> get(int id) async {
    final rows = await _db.rawQuery('$_selectWithCount WHERE s.id = ?', [id]);
    return rows.isEmpty ? null : Submission.fromRow(rows.first);
  }

  /// Assignments not yet sent, newest first.
  Future<List<Submission>> listUnsent() async {
    final rows = await _db.rawQuery(
      '$_selectWithCount WHERE s.status != ? ORDER BY s.updated_at DESC',
      [SubmissionStatus.sent.name],
    );
    return rows.map(Submission.fromRow).toList();
  }

  Future<void> setConfirmedDuplicates(int id, Set<String> keys) =>
      _update(id, {'confirmed_duplicates': jsonEncode(keys.toList()..sort())});

  /// Sent assignments, newest first.
  Future<List<Submission>> listSent() async {
    final rows = await _db.rawQuery(
      '$_selectWithCount WHERE s.status = ? ORDER BY s.sent_at DESC',
      [SubmissionStatus.sent.name],
    );
    return rows.map(Submission.fromRow).toList();
  }

  /// Every assignment, sent or not, newest first (for exports).
  Future<List<Submission>> listAll() async {
    final rows = await _db.rawQuery(
      '$_selectWithCount '
      'ORDER BY COALESCE(s.sent_at, s.updated_at, s.created_at) DESC',
    );
    return rows.map(Submission.fromRow).toList();
  }

  // Photo keeping (spec §8.1). Only sent assignments ever lose their
  // photos; failed, waiting and unsure ones keep them.

  /// Sent assignments that still have photos and were last sent before
  /// [cutoff]. Sending again restarts the clock.
  Future<List<Submission>> photosDueBefore(DateTime cutoff) async {
    final rows = await _db.rawQuery(
      'SELECT * FROM ($_selectWithCount) '
      'WHERE status = ? AND photos_deleted_at IS NULL AND resending = 0 '
      'AND last_sent_at IS NOT NULL AND last_sent_at < ? '
      'ORDER BY last_sent_at',
      [SubmissionStatus.sent.name, cutoff.toUtc().toIso8601String()],
    );
    return rows.map(Submission.fromRow).toList();
  }

  /// Sent assignments whose photos are still on the phone.
  Future<List<Submission>> sentWithPhotos() async {
    final rows = await _db.rawQuery(
      '$_selectWithCount WHERE s.status = ? AND s.photos_deleted_at IS NULL '
      'ORDER BY s.sent_at',
      [SubmissionStatus.sent.name],
    );
    return rows.map(Submission.fromRow).toList();
  }

  /// Records that the photos are being deleted. Returns false (and changes
  /// nothing) unless the assignment is sent, not being sent again, and
  /// still has its photos, so a send can never lose its photos midway.
  Future<bool> markPhotosDeleted(int id) async {
    final changed = await _db.rawUpdate(
      'UPDATE submissions SET photos_deleted_at = ? '
      'WHERE id = ? AND status = ? AND resending = 0 '
      'AND photos_deleted_at IS NULL',
      [_now(), id, SubmissionStatus.sent.name],
    );
    return changed == 1;
  }

  // Sending. Status changes are single UPDATEs guarded by the current
  // status, so two taps (or two screens) can never both start a send.

  /// Statuses from which a new send may start. needsAttention is only
  /// included when the student explicitly chooses "Send again".
  static const _sendableStatuses = ['draft', 'ready', 'failed'];

  /// Moves the submission to "sending" if it isn't already sending or sent.
  /// Returns false if another send is in progress or it was already sent.
  Future<bool> beginSending(
    int id, {
    required String senderEmail,
    required List<String> to,
    required List<String> cc,
    required String rfcMessageId,
    bool afterUncertainResult = false,
  }) async {
    final allowed = [
      ..._sendableStatuses,
      if (afterUncertainResult) SubmissionStatus.needsAttention.name,
    ];
    final changed = await _db.rawUpdate(
      'UPDATE submissions SET status = ?, sender_email = ?, '
      'to_recipients = ?, cc_recipients = ?, rfc_message_id = ?, '
      'send_attempts = send_attempts + 1, last_error = NULL, updated_at = ? '
      'WHERE id = ? AND status IN (${List.filled(allowed.length, '?').join(', ')})',
      [
        SubmissionStatus.sending.name,
        senderEmail,
        jsonEncode(to),
        jsonEncode(cc),
        rfcMessageId,
        _now(),
        id,
        ...allowed,
      ],
    );
    return changed == 1;
  }

  Future<void> markSent(int id, {String? providerMessageId}) async {
    final now = _now();
    await _db.transaction((txn) async {
      await txn.update(
        'submissions',
        {
          'status': SubmissionStatus.sent.name,
          'sent_at': now,
          'provider_message_id': providerMessageId,
          'last_error': null,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      await txn.rawInsert(
        'INSERT INTO send_log (submission_id, sent_at, provider_message_id, '
        'to_recipients, cc_recipients, is_resend) '
        'SELECT id, ?, ?, to_recipients, cc_recipients, 0 '
        'FROM submissions WHERE id = ?',
        [now, providerMessageId, id],
      );
    });
  }

  /// Every time this assignment was accepted by Gmail, oldest first.
  Future<List<SendRecord>> sendLog(int submissionId) async {
    final rows = await _db.query(
      'send_log',
      where: 'submission_id = ?',
      whereArgs: [submissionId],
      orderBy: 'sent_at, id',
    );
    return rows.map(SendRecord.fromRow).toList();
  }

  // Resending a sent assignment (the teacher lost it). The status stays
  // "sent"; a separate flag stops two resends running at once.

  Future<bool> beginResend(int id) async {
    final changed = await _db.rawUpdate(
      'UPDATE submissions SET resending = 1 '
      'WHERE id = ? AND status = ? AND resending = 0',
      [id, SubmissionStatus.sent.name],
    );
    return changed == 1;
  }

  Future<void> endResend(int id) => _db.update(
    'submissions',
    {'resending': 0},
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<void> recordResend(
    int id, {
    required String? providerMessageId,
    required List<String> to,
    required List<String> cc,
  }) => _db.insert('send_log', {
    'submission_id': id,
    'sent_at': _now(),
    'provider_message_id': providerMessageId,
    'to_recipients': jsonEncode(to),
    'cc_recipients': jsonEncode(cc),
    'is_resend': 1,
  });

  Future<void> markFailed(int id, String error) => _update(id, {
    'status': SubmissionStatus.failed.name,
    'last_error': error,
  });

  /// Sent or not is unknown; the student must check before resending.
  Future<void> markNeedsAttention(int id, String error) => _update(id, {
    'status': SubmissionStatus.needsAttention.name,
    'last_error': error,
  });

  /// After a crash or the app being closed mid-send, the outcome is
  /// unknown. Called at startup.
  Future<void> recoverInterruptedSends() async {
    await _db.update(
      'submissions',
      {
        'status': SubmissionStatus.needsAttention.name,
        'last_error': 'interrupted',
        'updated_at': _now(),
      },
      where: 'status = ?',
      whereArgs: [SubmissionStatus.sending.name],
    );
    // An interrupted resend leaves the assignment "sent"; the student can
    // check Gmail's Sent folder and resend again if needed.
    await _db.update('submissions', {'resending': 0});
  }

  /// Moves an unsent assignment to another class (the student picked the
  /// wrong one). Who it goes to follows the class, so nothing else changes.
  Future<void> setClass(
    int id, {
    required int classId,
    required String className,
  }) => _update(id, {'class_id': classId, 'class_name': className});

  /// Renames an unsent assignment.
  Future<void> rename(int id, String assignmentName) {
    final name = assignmentName.trim();
    if (name.isEmpty) throw ArgumentError.value(assignmentName, 'name');
    return _update(id, {'assignment_name': name});
  }

  /// Makes a new, unsent copy of assignment [fromId] for another class,
  /// with the same name and pages, for sending to the right teacher after
  /// it went to the wrong one. [pathFor] gives each page file's path in the
  /// new assignment's folder; copying the files is up to the caller.
  /// Returns the new assignment's id.
  Future<int> copyToClass(
    int fromId, {
    required int classId,
    required String className,
    required String Function(String relativePath, int newId) pathFor,
  }) => _db.transaction((txn) async {
    final source = (await txn.query(
      'submissions',
      where: 'id = ?',
      whereArgs: [fromId],
    )).single;
    final pages = await txn.query(
      'submission_pages',
      where: 'submission_id = ?',
      whereArgs: [fromId],
      orderBy: 'page_number, id',
    );
    final now = _now();
    final newId = await txn.insert('submissions', {
      'class_id': classId,
      'class_name': className,
      'assignment_name': source['assignment_name'],
      'expected_pages': pages.length,
      'status': SubmissionStatus.draft.name,
      'extra_cc': jsonEncode(const <String>[]),
      'removed_cc': jsonEncode(const <String>[]),
      'created_at': now,
      'updated_at': now,
    });
    final newIds = <int, int>{};
    for (final row in pages) {
      final copy = Map<String, Object?>.of(row)
        ..remove('id')
        ..['submission_id'] = newId
        ..['original_path'] = pathFor(row['original_path']! as String, newId)
        ..['created_at'] = now;
      final processed = row['processed_path'];
      if (processed is String) {
        copy['processed_path'] = pathFor(processed, newId);
      }
      newIds[row['id']! as int] = await txn.insert('submission_pages', copy);
    }
    // Pages the student already said aren't repeats stay settled.
    final confirmed = <String>[];
    for (final key in _stringListOf(source['confirmed_duplicates'])) {
      final ids = key.split('-').map(int.tryParse).toList();
      if (ids.length != 2) continue;
      final a = newIds[ids[0]];
      final b = newIds[ids[1]];
      if (a != null && b != null) confirmed.add(a < b ? '$a-$b' : '$b-$a');
    }
    confirmed.sort();
    await txn.update(
      'submissions',
      {'confirmed_duplicates': jsonEncode(confirmed)},
      where: 'id = ?',
      whereArgs: [newId],
    );
    return newId;
  });

  /// Changes how many pages the student says the assignment has.
  Future<void> setExpectedPages(int id, int expectedPages) {
    if (expectedPages < 1) {
      throw ArgumentError.value(expectedPages, 'expectedPages', 'must be > 0');
    }
    return _update(id, {'expected_pages': expectedPages});
  }

  /// Deletes the submission and its page records (not the image files).
  Future<void> delete(int id) async {
    await _db.delete('submissions', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> _update(int id, Map<String, Object?> values) async {
    await _db.update(
      'submissions',
      {...values, 'updated_at': _now()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // Pages

  Future<List<SubmissionPage>> pages(int submissionId) async {
    final rows = await _db.query(
      'submission_pages',
      where: 'submission_id = ?',
      whereArgs: [submissionId],
      orderBy: 'page_number, id',
    );
    return rows.map(SubmissionPage.fromRow).toList();
  }

  Map<String, Object?> _pageValues(
    String originalPath,
    PageAnalysis? a,
    String? processedPath,
  ) => {
    'original_path': originalPath,
    'processed_path': a != null && a.processed ? processedPath : null,
    'page_find': a?.pageFind.name,
    'page_corners': a?.corners?.toJson(),
    'quarter_turns': 0,
    'use_original': 0,
    'cropped_by_hand': 0,
    'width': a?.width,
    'height': a?.height,
    'blur_score': a?.metrics.blurScore,
    'brightness': a?.metrics.brightness,
    'contrast': a?.metrics.contrast,
    'quality_issues': jsonEncode([
      for (final issue
          in a?.issues ??
              const [
                QualityIssue(
                  QualityIssueKind.notChecked,
                  IssueSeverity.warning,
                ),
              ])
        issue.toJson(),
    ]),
    'quality_acknowledged': 0,
    'features': a?.features.encode(),
    'created_at': _now(),
  };

  /// Adds a page at the end. [analysis] is null if the photo couldn't be
  /// analyzed; the page is kept and flagged for a manual look.
  Future<int> addPage(
    int submissionId,
    String originalPath,
    PageAnalysis? analysis, {
    String? processedPath,
  }) async {
    final id = await _db.transaction((txn) async {
      final next = await txn.rawQuery(
        'SELECT COALESCE(MAX(page_number), 0) + 1 AS next '
        'FROM submission_pages WHERE submission_id = ?',
        [submissionId],
      );
      return txn.insert('submission_pages', {
        'submission_id': submissionId,
        'page_number': next.first['next'],
        ..._pageValues(originalPath, analysis, processedPath),
      });
    });
    await _update(submissionId, const {});
    return id;
  }

  /// Replaces a page's photo with a retake, keeping its position. The page
  /// gets a new id, so earlier duplicate confirmations no longer apply.
  Future<int> replacePage(
    SubmissionPage old,
    String originalPath,
    PageAnalysis? analysis, {
    String? processedPath,
  }) async {
    final id = await _db.transaction((txn) async {
      await txn.delete(
        'submission_pages',
        where: 'id = ?',
        whereArgs: [old.id],
      );
      return txn.insert('submission_pages', {
        'submission_id': old.submissionId,
        'page_number': old.pageNumber,
        ..._pageValues(originalPath, analysis, processedPath),
      });
    });
    await _update(old.submissionId, const {});
    return id;
  }

  /// Saves a new cropped/turned copy of a page, or the choice to use the
  /// original photo.
  Future<void> updatePageImage(
    SubmissionPage page, {
    required String? processedPath,
    required PageCorners? corners,
    required int quarterTurns,
    required bool useOriginal,
    bool? croppedByHand,
  }) async {
    await _db.update(
      'submission_pages',
      {
        'processed_path': processedPath,
        'page_corners': corners?.toJson(),
        'quarter_turns': quarterTurns,
        'use_original': useOriginal ? 1 : 0,
        if (croppedByHand != null) 'cropped_by_hand': croppedByHand ? 1 : 0,
      },
      where: 'id = ?',
      whereArgs: [page.id],
    );
    await _update(page.submissionId, const {});
  }

  /// Removes a page record and renumbers the rest (not the image file).
  Future<void> deletePage(SubmissionPage page) async {
    await _db.transaction((txn) async {
      await txn.delete(
        'submission_pages',
        where: 'id = ?',
        whereArgs: [page.id],
      );
      await txn.rawUpdate(
        'UPDATE submission_pages SET page_number = page_number - 1 '
        'WHERE submission_id = ? AND page_number > ?',
        [page.submissionId, page.pageNumber],
      );
    });
    await _update(page.submissionId, const {});
  }

  /// Saves a new page order: [pageIds] from first page to last.
  Future<void> setPageOrder(int submissionId, List<int> pageIds) async {
    final batch = _db.batch();
    for (var i = 0; i < pageIds.length; i++) {
      batch.update(
        'submission_pages',
        {'page_number': i + 1},
        where: 'id = ? AND submission_id = ?',
        whereArgs: [pageIds[i], submissionId],
      );
    }
    await batch.commit(noResult: true);
    await _update(submissionId, const {});
  }

  /// Saves the page's warnings after it was checked again. If a warning
  /// appears that wasn't there before, the student's earlier "Looks fine"
  /// no longer applies. Returns the warnings that are new.
  Future<List<QualityIssue>> updatePageQuality(
    SubmissionPage page,
    PageCheck check,
  ) async {
    final before = {for (final i in page.issues) (i.kind, i.severity)};
    final added = [
      for (final i in check.issues)
        if (!before.contains((i.kind, i.severity))) i,
    ];
    await _db.update(
      'submission_pages',
      {
        'blur_score': check.metrics.blurScore,
        'brightness': check.metrics.brightness,
        'contrast': check.metrics.contrast,
        'quality_issues': jsonEncode([
          for (final i in check.issues) i.toJson(),
        ]),
        if (added.isNotEmpty) 'quality_acknowledged': 0,
      },
      where: 'id = ?',
      whereArgs: [page.id],
    );
    return added;
  }

  Future<void> acknowledgeQuality(int pageId) async {
    await _db.update(
      'submission_pages',
      {'quality_acknowledged': 1},
      where: 'id = ?',
      whereArgs: [pageId],
    );
  }
}
