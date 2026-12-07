import '../domain/email_address.dart';

/// Trims [value] and turns blank text into `null`.
String? cleanOptional(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

class StudentProfile {
  const StudentProfile({
    required this.firstName,
    required this.lastName,
    this.schoolName,
    this.grade,
  });

  factory StudentProfile.fromRow(Map<String, Object?> row) => StudentProfile(
        firstName: row['first_name']! as String,
        lastName: row['last_name']! as String,
        schoolName: row['school_name'] as String?,
        grade: row['grade'] as String?,
      );

  final String firstName;
  final String lastName;
  final String? schoolName;
  final String? grade;

  String get fullName => '${firstName.trim()} ${lastName.trim()}'.trim();

  Map<String, Object?> toRow() => {
        'first_name': firstName.trim(),
        'last_name': lastName.trim(),
        'school_name': cleanOptional(schoolName),
        'grade': cleanOptional(grade),
      };
}

/// A class/subject and who receives its assignments.
class SchoolClass {
  const SchoolClass({
    this.id,
    required this.subjectName,
    this.teacherName,
    this.teacherEmail,
    this.additionalTeacherEmails = const [],
    this.ccEmails = const [],
    this.active = true,
    this.sortOrder = 0,
  });

  final int? id;
  final String subjectName;
  final String? teacherName;

  /// Primary teacher; always placed in To.
  final String? teacherEmail;

  /// Extra teachers explicitly configured to also be in To.
  final List<String> additionalTeacherEmails;

  /// CC addresses for this class only (added to the global defaults).
  final List<String> ccEmails;

  /// Archived classes are inactive but keep their history.
  final bool active;
  final int sortOrder;

  bool get hasValidTeacherEmail =>
      teacherEmail != null && EmailAddress.isValid(teacherEmail!);

  SchoolClass copyWith({int? id, bool? active, int? sortOrder}) => SchoolClass(
        id: id ?? this.id,
        subjectName: subjectName,
        teacherName: teacherName,
        teacherEmail: teacherEmail,
        additionalTeacherEmails: additionalTeacherEmails,
        ccEmails: ccEmails,
        active: active ?? this.active,
        sortOrder: sortOrder ?? this.sortOrder,
      );
}

/// A default CC recipient copied on every assignment (e.g. a parent).
class GlobalCcRecipient {
  const GlobalCcRecipient({
    this.id,
    required this.email,
    this.enabled = true,
    this.sortOrder = 0,
  });

  factory GlobalCcRecipient.fromRow(Map<String, Object?> row) =>
      GlobalCcRecipient(
        id: row['id']! as int,
        email: row['email']! as String,
        enabled: row['enabled'] == 1,
        sortOrder: row['sort_order']! as int,
      );

  final int? id;
  final String email;
  final bool enabled;
  final int sortOrder;
}
