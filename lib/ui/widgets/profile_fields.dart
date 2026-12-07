import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../theme.dart';

/// Holds the text controllers for the student profile form.
class ProfileControllers {
  ProfileControllers([StudentProfile? profile])
      : firstName = TextEditingController(text: profile?.firstName),
        lastName = TextEditingController(text: profile?.lastName),
        school = TextEditingController(text: profile?.schoolName),
        grade = TextEditingController(text: profile?.grade);

  final TextEditingController firstName;
  final TextEditingController lastName;
  final TextEditingController school;
  final TextEditingController grade;

  StudentProfile toProfile() => StudentProfile(
        firstName: firstName.text.trim(),
        lastName: lastName.text.trim(),
        schoolName: school.text,
        grade: grade.text,
      );

  void dispose() {
    firstName.dispose();
    lastName.dispose();
    school.dispose();
    grade.dispose();
  }
}

/// The student profile fields; place inside a [Form].
class ProfileFields extends StatelessWidget {
  const ProfileFields({super.key, required this.controllers});

  final ProfileControllers controllers;

  static String? _required(String? value, String message) =>
      (value == null || value.trim().isEmpty) ? message : null;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: controllers.firstName,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'First name *'),
          validator: (v) => _required(v, 'Enter the student’s first name.'),
        ),
        const SizedBox(height: kGap),
        TextFormField(
          controller: controllers.lastName,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Last name *'),
          validator: (v) => _required(v, 'Enter the student’s last name.'),
        ),
        const SizedBox(height: kGap),
        TextFormField(
          controller: controllers.school,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'School (optional)'),
        ),
        const SizedBox(height: kGap),
        TextFormField(
          controller: controllers.grade,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Grade (optional)'),
        ),
      ],
    );
  }
}
