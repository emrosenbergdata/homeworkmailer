# HomeworkMailer — notes for Claude

Flutter app (Android first, iOS-ready) that lets a student photograph homework pages, validates them, and emails them to the teacher from the student's own Gmail account.

**Source of truth:** [docs/requirements.md](docs/requirements.md) (converted from `specifications/homeworkmailer_Requirements_Specification_Updated.docx`). If the README and the spec disagree, the spec wins.

## Decisions already made
- Framework: **Flutter/Dart**. Python is for offline tooling only, never the app runtime.
- Image checks live in `lib/imaging/` (pure Dart, no Flutter imports). Calibrate thresholds with `dart run tool/calibrate.dart <photo folder>`, which uses the exact same code as the app (chosen over a Python port so numbers match).
- First email provider: **personal Gmail** via Gmail API, `gmail.send` scope only, OAuth with PKCE. Other providers come later behind the same adapter interface.
- Recipient verification follows spec §7.3 (syntax + MX check, explicit opt-in verification, "Unverified" is a warning, not a blocker).
- **Android first**; no Mac available yet. Keep code iOS-compatible but don't claim iOS builds work.
- Build a core MVP first: setup → classes/CC → capture → page-count/duplicate/quality checks → spoken warnings → automatic send → history. Then exports, retention, verification.

## Rules from the spec (non-negotiable)
- No paid services, analytics, ads, or external AI/OCR/image APIs. Image processing runs on-device.
- Never store email passwords. OAuth tokens only in platform secure storage (Keystore/Keychain), never in SQLite, logs, or source. No client secrets in the app.
- Sender is always the student's own connected account; parent addresses are CC only.
- Never delete images for failed, pending, or ambiguous submissions. Originals are never overwritten; edits produce derived copies.
- Logs must not contain personal data (names, addresses, tokens).
- Don't claim the teacher received or read an email — only that the provider accepted it.
- Separate modules for image processing, duplicate detection, validation, database, email composition, and UI.
- Thresholds (blur, duplicates, exposure) are configurable, not hard-coded magic numbers.

## Working with the user
- New to this toolchain: give click-by-click Windows instructions when they must act.
- Ask before installing, changing system settings, or deleting files.
- Build in small milestones; run `flutter analyze` and `flutter test` before each commit; commit each milestone.

## Commands
- `flutter analyze` — static checks
- `flutter test` — unit/widget tests
- `flutter run` — run on the running emulator (`flutter devices` to list)
