ASSIGNMENT
SUBMISSION APP

Complete Product Specification & Coding-AI Build Prompt

Cross-platform mobile application for photographing, validating,
and emailing student assignments

| PRIMARY OBJECTIVE Build a complete, usable mobile application for iPhone and Android. A student selects a class, enters an assignment name and expected page count, photographs the pages, and submits them. The app validates the photographs and automatically emails the assignment to the teacher, copying configured parent/student recipients. The student should not have to open an email app or manually send an email. |
|---|

REVISION: The student’s own existing email account is the sender. A parent/guardian account must not be used as the sender, and students must not be required to create a new or dedicated email account. Provider compatibility depends on available APIs, OAuth permissions, and school/tenant policies.
REVISION 2: Adds recipient email verification, downloadable submission-history exports, and explicit local assignment-image retention, export, and backup requirements.

IMPORTANT: This document is intended to be uploaded to a coding AI as the project’s primary requirements and implementation prompt.

# Instructions to the Coding AI

Act as the lead mobile-app architect, senior Python developer, UI/UX designer, and QA engineer. Build the complete project described in this specification. Do not stop at a plan, mockup, tutorial, or isolated code samples. Create the project files, implement the application, run available tests, fix errors, and provide clear instructions for building and installing the app on both Android and iOS.

| DELIVERY EXPECTATION Deliver a functioning end-to-end application, with all source code, configuration templates, database setup, tests, and build/deployment instructions. Clearly identify any step that requires a human action, such as creating a Google Cloud project, configuring OAuth credentials, approving a Google consent screen, or signing an iOS build. |
|---|

# 1. Product Overview

The app is a simple assignment-submission utility for a student. Its central purpose is to remove friction from submitting handwritten or paper-based school assignments. The student should be able to complete a normal submission quickly, with minimal typing and as few screens and decisions as possible.

## 1.1 Target platforms and development priorities

- Must support both Android and iPhone.

- Prefer a shared codebase and free/open-source libraries wherever practical.

- The user prefers a Python-based solution and already has experience with Python and Anaconda.

- Evaluate a Python-first cross-platform framework such as Kivy, but do not force a technology choice if it prevents reliable iOS/Android camera, OAuth, email, or packaging support.

- If a hybrid/native component is needed for camera, secure credential storage, text-to-speech, or OAuth, implement it cleanly and document why.

- Do not use paid AI APIs, paid OCR services, paid image-recognition services, or mandatory paid cloud infrastructure.

- The app should operate locally for setup data, image processing, duplicate checks, and validation. Internet access is required for email sending and the relevant provider’s authentication service.

- Do not add unrelated features or unnecessary AI/agent functionality.

## 1.2 Core user experience

- Student opens the app.

- Student selects a previously configured class/subject.

- Teacher recipient is filled automatically.

- Student enters the assignment name.

- Student specifies the expected number of pages.

- Student photographs each page using the in-app camera workflow.

- App checks page count, possible duplicates, and image quality.

- Student reviews the captured pages and corrects any flagged issues.

- Student taps Submit Assignment once.

- App sends the email automatically from the student’s connected existing email account, with the teacher in To and default/optional recipients in CC.

- App confirms that the selected email provider accepted the message for sending and records the submission.

# 2. Initial Setup and Settings Menu

The setup menu is a required core feature, not an optional future enhancement. It should be accessible from the main screen through a clearly visible Settings icon or menu. On first launch, the app should guide the parent/user through a short setup wizard. Setup should only need to be completed once, with the ability to edit all details later.

## 2.1 Student profile

- Student’s first and last name (required).

- Optional school name.

- Optional grade/year.

- The student’s existing email address, normally populated from the connected sender account; allow editing only through the account-connection flow.

- Allow the profile to be edited later.

- Use the student’s name in the generated email sign-off and email subject. Use the connected student email account as the sender.

| EMAIL PROVIDER AUTHENTICATION REALITY The coding AI must not pretend that email sending works without provider authorization and any required app registration. Implement the supported provider adapter(s) and provide exact setup instructions. Explain Google OAuth testing-mode restrictions, Microsoft consent/tenant policies, and school-managed account restrictions where relevant. Do not embed confidential client secrets or tokens in the app. |
|---|

## 2.2 Student-owned email account and provider integrations

The sender must be the student’s own existing email account. Do not require the student to create a new account, use a dedicated app-only account, or send from a parent/guardian account. Parent and guardian addresses are optional CC recipients only; they are never substituted as the sender.

During setup, the student (with parent/guardian assistance where appropriate) connects and authorizes the email account they already use. The app must identify the provider and determine whether that account supports a secure, permitted programmatic send flow before marking setup complete.

Provider support must be modular. Implement provider-specific adapters rather than assuming every email address can be sent through selected email provider. Prioritize:

• Gmail / Google Workspace: Google OAuth 2.0 and the Gmail API, using the narrowest practical send permission (for example, gmail.send).

• Outlook.com / Microsoft 365 / school Microsoft accounts: Microsoft identity platform OAuth 2.0 and Microsoft Graph sendMail, with the least-privilege delegated permission that supports sending (typically Mail.Send).

• School-managed Google Workspace accounts: use the Google integration where enabled, while explicitly handling school administrator restrictions, third-party app access policies, OAuth consent, and domain-specific controls.

• Other email providers: support only when the provider offers a documented, secure OAuth/API or appropriately secured SMTP method that can be implemented and maintained. Do not claim universal compatibility.

Some school-managed accounts may block third-party applications, require administrator approval, or prohibit sending through an external app. The app must explain the specific limitation and offer a clear next step (for example, ask the school administrator whether the app can be approved). Never silently switch to a parent account, a different sender, or a newly created account.

Do not request or store the student’s email password. OAuth access and refresh tokens must be stored in platform-protected storage (Android Keystore / iOS Keychain through an appropriate library or native bridge), not plain-text SQLite, source code, logs, or configuration files. Use PKCE where supported for public mobile clients; do not embed confidential client secrets in the app.

Do not use generic username/password SMTP as the default integration. If a provider has no supported API but does support an app-specific password or other secure SMTP authorization, it may be offered only as an explicitly documented, optional provider-specific fallback after the user understands the security and provider-policy implications. Never ask for the ordinary account password.

Show the connected provider and exact sender email address prominently. Provide connection status, reconnect, change-account, and disconnect controls. Before the first submission, clearly confirm that the sender is the student’s own account. If authorization expires or is revoked, preserve the assignment and request reconnection.

Document separate setup instructions, OAuth scopes, consent requirements, provider limitations, rate limits, and app-registration requirements for each implemented provider. The coding AI must distinguish integrations that are fully implemented and tested from those that are only architecturally prepared or not supported.

The teacher’s address and all CC recipients may use any valid email domain; recipient domains do not need to match the student’s sender provider.

## 2.3 Class / subject management

The user must be able to add and manage multiple classes. Each class record should contain:

- Class/subject name (required), e.g., Chemistry, English, Algebra, History.

- Teacher name (optional but recommended).

- Teacher email address (required for a class that can be used for submissions).

- One or more additional teacher email addresses if needed. Provide a clear rule for whether multiple teachers are all in To or whether one is the primary recipient and others are CC; default to one primary teacher in To and allow additional teacher recipients to be configured explicitly.

- Class-specific default CC email addresses (optional).

- Active/inactive status, so old classes can be archived without losing submission history.

- Edit, delete, reorder, and archive class records.

- Prevent accidental duplicate class entries where practical, but allow similar names if the user chooses.

- Validate email address format and clearly identify invalid entries.

- Allow the user to add a class at any time without resetting other settings.

## 2.4 CC recipient management

CC recipients are important. The app should support both global default CC addresses and class-specific CC addresses. This allows parents to receive copies of all assignments, while a particular class can have additional recipients if desired.

- Global default CC list: one or more parent/guardian/student email addresses applied to every assignment by default.

- Class-specific CC list: optional additional addresses associated with an individual class.

- Per-assignment CC editing: on the assignment screen, provide a compact optional CC control to add/remove recipients for this submission only.

- Automatically combine global and class-specific CC addresses, remove duplicate addresses without regard to capitalization, and show the final CC list before submission.

- Allow CC defaults to be enabled/disabled by the parent/user in Settings.

- Do not require the student to type CC addresses for ordinary submissions.

- Never place the teacher in CC by default; the primary teacher address belongs in To.

- Allow any valid email domain, not just selected email provider.

## 2.5 Setup wizard and settings navigation

- First-launch wizard should collect the student’s name, connect and authorize the student’s existing email account with a supported provider, configure at least one class/subject with teacher email, and optionally collect global CC recipients.

- Allow the user to skip optional fields and finish setup when the minimum required information is present.

- Clearly indicate missing setup items that prevent sending.

- Settings sections: Student Profile; Student Email Account; Classes & Teachers; Default CC Recipients; Voice & Accessibility; Submission History; About/Help.

- Verify the student's connected sender account through successful provider OAuth authorization and confirmation of the required send permission. Do not send a separate test email to the sender unless needed for troubleshooting and explicitly requested. For teacher and CC recipient addresses, provide recipient-address verification as described in Section 7.3.

# 3. Main Assignment Submission Workflow

## 3.1 Main screen

- Display a clear primary action such as 'Submit an Assignment'.

- Display configured active classes in a simple list or dropdown.

- Provide access to Settings and Submission History.

- Avoid clutter, advertising, unnecessary onboarding after setup, or excessive confirmation screens.

## 3.2 Assignment details

- Select class/subject (required).

- Auto-populate the teacher’s To email from the selected class.

- Assignment name (required).

- Expected number of pages (required positive integer).

- Optional per-assignment CC editor, prefilled with global and class-specific defaults.

- Allow recipient details to be viewed and corrected before capture/submission. Any temporary recipient edit should not silently overwrite the saved class default; offer an explicit 'update class default' action if appropriate.

- The student should not have to enter their own name each time; use the saved profile.

## 3.3 Photograph capture

- Use the phone’s rear camera by default.

- Show expected page count and progress, e.g., 'Page 2 of 4'.

- Provide a clear capture button and a retake option.

- Allow the student to capture pages in sequence.

- Allow review, deletion, retaking, and reordering before submission.

- Do not assume one camera capture always equals one physical page; each captured image is treated as one submitted page.

- Preserve sufficient resolution for handwritten work to remain legible.

- Support common paper sizes and portrait/landscape pages.

- Keep images local until the email is successfully submitted, then apply the configured retention policy.

# 4. Image Processing and Quality Checks

Use free, locally running libraries. Preferred options include OpenCV, Pillow, NumPy, ImageHash, and Tesseract OCR. Do not send homework images to a third-party recognition API.

## 4.1 Document processing

- Detect page/document boundaries where practical.

- Perspective-correct and crop the page where detection is reliable.

- Rotate/deskew pages where possible.

- Offer grayscale or contrast enhancement while preserving readability.

- Do not aggressively threshold or process images in a way that removes pencil marks, colored annotations, diagrams, or faint handwriting.

- Retain an original capture or provide a way to revert if automatic enhancement damages readability.

- Store processed pages in a consistent format and order; JPEG is acceptable for photographs, while PDF bundling may be offered as an optional future feature.

## 4.2 Image quality checks

- Detect likely blur using an appropriate OpenCV metric, such as variance of the Laplacian, calibrated on real sample photographs.

- Detect very dark, overexposed, or low-contrast images.

- Detect likely cut-off page edges where possible.

- Show a clear warning and allow retaking a flagged image.

- Use thresholds that can be tuned; do not claim perfect detection.

- A quality warning should identify the affected page and explain what to do.

# 5. Page Count and Duplicate Detection

## 5.1 Page-count validation

- Compare the expected page count with the number of captured page images.

- If captured count is less than expected, block submission and display: 'The number of pages does not match. You expected [X] pages but captured [Y]. Please photograph the missing page(s).'

- If captured count is greater than expected, block submission and display: 'The number of pages does not match. You expected [X] pages but captured [Y]. Please review the extra page(s).'

- Play a spoken version of the error using native device text-to-speech.

- Display a persistent visual count throughout capture.

- Do not allow the student to bypass a page-count mismatch silently. If an intentional exception is supported, require an explicit, clearly worded override and record it; preferably omit overrides from the first release.

## 5.2 Duplicate detection

- Use perceptual hashing (e.g., pHash via ImageHash) as the first duplicate check.

- Account for small differences caused by rotation, resizing, lighting, or camera angle.

- Where useful, add OpenCV image-feature or structural-similarity comparison.

- Optionally use local OCR text similarity as a secondary signal, not as the only duplicate test.

- Compare each newly captured page with all previously captured pages in the current assignment.

- Flag likely duplicates and identify the page numbers involved, e.g., 'Pages 2 and 3 may be duplicates.'

- Do not automatically delete a suspected duplicate. Let the student inspect, retake, or explicitly confirm it is intentional.

- Tune thresholds using a test set of real homework images. Document false-positive and false-negative limitations.

- Submission should be blocked while an unresolved likely duplicate warning exists, unless the student explicitly confirms that the repeated pages are intentional.

## 5.3 Validation gate

The Submit Assignment action should be enabled only when:

- The number of captured pages equals the expected page count.

- There are no unresolved likely duplicate warnings.

- All pages have passed hard quality checks; softer warnings may be acknowledged.

- A valid teacher To address is present.

- The student’s existing email account is connected and authorized with a supported provider.

- At least one assignment image is attached.

- The assignment name and student name are available.

# 6. Spoken Feedback and Accessibility

- Use the phone’s native text-to-speech engine; no paid speech API.

- At minimum, speak the page-count mismatch message exactly: 'The number of pages does not match. Please check your assignment.'

- Speak duplicate warnings and important capture guidance where practical.

- Provide visual text for every spoken message; do not rely on audio alone.

- Allow voice feedback to be turned off or have volume/speech settings adjusted.

- Use large, high-contrast controls and simple language suitable for school-age users.

- Avoid requiring precise typing wherever a selection control can be used.

# 7. Automatic Email Sending

Automatic sending is a core requirement. The student should not be taken to selected email provider or another email composer, and should not have to press Send in a separate app. After validation, the student taps the app’s Submit Assignment button once. The app sends the email in the background through the student’s connected existing email account using the appropriate provider integration.

## 7.1 Email composition

- From: the student’s connected existing email account. The app must not substitute a parent/guardian or app-owned account.

- To: primary teacher email associated with the selected class, unless the student has made a permitted per-submission change.

- CC: global default CC recipients plus class-specific CC recipients plus any optional per-assignment recipients.

- Subject format: '[Class/Subject] – [Assignment Name] – [Student Name]'.

- Body should be short, polite, and consistent, for example: 'Hello, Attached is my [Assignment Name] for [Class]. Thank you, [Student Name].'

- Attach all assignment pages in the correct order.

- Use clear attachment filenames, e.g., Chemistry_Chapter_6_Page_01.jpg.

- Do not attach thumbnails or duplicate copies of images.

- Handle provider-specific attachment/message size limits, throttling, and network errors gracefully.

- Construct a standards-compliant MIME message or provider-native message payload, then use the selected provider’s supported send API (for example, Gmail API or Microsoft Graph).

## 7.2 Sending status and retry behavior

- Show a sending indicator while the request is in progress.

- On provider API success, record the provider message ID or equivalent transaction identifier when available and mark the submission 'Sent'.

- Use wording such as 'Email sent successfully' or 'Your email provider accepted the message for sending.' Do not claim the teacher received or read it.

- If sending fails, retain the assignment images and details locally and show a clear error.

- Provide a Retry Sending action.

- Prevent accidental duplicate emails if the student taps Submit repeatedly or the network response is ambiguous. Implement an idempotency/submission-state strategy and explain how ambiguous send outcomes are handled.

- Do not delete local assignment images until sending success is confirmed and the retention policy permits deletion.

- Do not automatically retry indefinitely. Make retry behavior bounded and transparent.

## 7.3 Recipient email address validation and verification

Whenever a teacher, additional teacher, or CC email address is added or changed, validate its syntax immediately and normalize it for duplicate checking while preserving the entered display form.

Where technically feasible, perform a domain-level mail-exchange (MX) lookup to identify domains that are not configured to receive email. Treat this only as a preliminary check; MX records do not prove that a particular mailbox exists or is active.

Provide a clear 'Verify email' action that sends a verification message containing a one-time code or confirmation link to the address being checked. Mark the address Verified only after the code/link is successfully confirmed.

Do not send verification messages automatically on every edit. Explain what will be sent and require an explicit user action. Allow the user to resend an expired verification message.

Store verification status and timestamp per recipient address. If an address is edited, invalidate its previous verification status. If verification is unavailable for a provider or recipient type, label the address Unverified rather than incorrectly marking it Verified.

Do not require a teacher to complete verification as a hard prerequisite for a student to submit an assignment in the first release. Show an unverified warning and allow the user/parent to proceed after acknowledging it, unless the address fails syntax/domain checks.

A successful OAuth connection and granted send permission verifies access to the student's sender account; a separate recipient-style confirmation email to the student's own address is not normally required.

Do not interpret a lack of an immediate bounce as proof of delivery. Email delivery failures can be delayed, and the app cannot guarantee mailbox existence or inbox placement merely from a successful send API response.

# 8. Submission History and Data Management

- Maintain a local history of submissions with date/time, class, assignment name, teacher recipient, CC recipients, page count, sending status, and provider message ID or transaction identifier when available.

- Show statuses such as Draft, Ready, Sending, Sent, Failed, and Needs Attention.

- Allow the user to inspect past submission metadata.

Provide an in-app action to export/download submission history as a CSV file that opens in spreadsheet applications. Include, at minimum, submission date/time, class, assignment name, student sender address, To recipients, CC recipients, expected and actual page counts, sending status, provider message/transaction ID when available, and any failure/retry status.

Also offer a human-readable PDF history report. Let the user choose a date range and whether to include all submission statuses or sent submissions only. The export must be generated locally and shared/saved through the device's native file-saving/share interface.

History exports must not include OAuth tokens, passwords, or unnecessary sensitive data. Make clear that the CSV/PDF is a record of the app's submission activity, not proof that a teacher received or read an email.

Provide a separate option to export the actual images for one assignment or a selected group of assignments as a ZIP archive, with a manifest identifying assignment, page order, and original filenames. Do not silently include photographs in the CSV/PDF history export.

- Allow retry of failed submissions.

- Do not imply that the app can verify the teacher opened or read the message.

- Retain original assignment photographs in the app's private local storage after successful sending for a default period of 90 days, so the student can recover or re-export work if an email is lost or there is a submission dispute. In Settings, allow the user/parent to choose 30 days, 90 days, 1 year, or retain until manually deleted. Explain the storage/privacy trade-off and show the selected policy. Never delete images for a failed, pending, or ambiguous submission.

- Provide controls to delete an individual assignment's images, delete all local images, or clear submission history, with clear confirmation and an explanation of what will be lost. Deleting images must not silently delete the corresponding history record unless the user explicitly chooses that.

## 8.1 Assignment image storage, protection, and backup

Store captured original photographs in the application's private sandbox/container, not in the public photo gallery by default. Keep image files separate from SQLite metadata; store only file references, page order, hashes, validation results, and retention metadata in the database.

Do not upload assignment photographs to the app developer's server, a cloud database, analytics, or an external image/OCR service. Local-only storage is the default.

Preserve the original photograph. Any crop, rotation, enhancement, resizing, or compression used for email attachments must create a separate derived copy; never destructively overwrite the original.

Protect retained image files using platform-appropriate at-rest protection. Where application-level encryption is used, protect encryption keys with iOS Keychain / Android Keystore-backed mechanisms. Do not store encryption keys alongside the encrypted images or in plain-text SQLite.

Provide an in-app way to view, re-export, and delete retained assignment images. The student should be able to reopen a past submission and see whether its images are still available locally.

Warn that local-only images may be lost if the app is uninstalled, app data is cleared, or the device is lost/damaged. Encourage periodic export of important assignments. Do not promise that device-level cloud backup will preserve app data unless this is specifically implemented and tested.

Do not enable automatic third-party cloud backup in the first release. A future optional backup integration may allow a user-selected storage provider, but it must be opt-in, clearly disclosed, encrypted before upload where feasible, and must not be required for normal app operation.

Use safe file names, prevent path traversal, enforce storage quotas or provide storage-usage information, and handle low-storage conditions without deleting unsent or unexported assignment files.

- Use SQLite for local structured data and the app’s private storage for image files.

- Do not upload assignment images to a cloud database or analytics service.

# 9. Suggested Data Model

Implement a clear, versioned local database schema. Suggested entities:

| Entity | Important fields | Purpose |
|---|---|---|
| StudentProfile | id, full_name, school_name, grade, optional_email | Student identity and email sign-off |
| Class | id, subject_name, teacher_name, teacher_email, active | Saved classes and primary teacher |
| ClassCC | id, class_id, email | Class-specific CC recipients |
| GlobalCC | id, email, enabled | Default CC recipients for all assignments |
| Submission | id, class_id, assignment_name, expected_pages, status, created_at, sent_at, provider_message_id | Assignment record and sending state |
| SubmissionPage | id, submission_id, page_number, original_path, processed_path, quality_status, hash_value | Captured page files and validation metadata |

The schema may be improved by the implementation agent, but it must preserve the functional requirements. Use migrations or a schema-version mechanism so future app updates do not destroy existing settings/history.

# 10. Security, Privacy, and Child-Safety Considerations

- Treat student names, school information, teacher addresses, assignment images, and email-account authorization credentials as private.

- Do not store email passwords.

- Store provider OAuth tokens in secure OS-backed storage; never store them in plain-text SQLite.

- Do not include credentials, tokens, or personal information in logs.

- Do not use third-party analytics or advertising SDKs.

- Do not upload assignment photographs to external AI/OCR services.

- Use local processing for image validation.

- Provide clear student/parent control over connecting the student’s own sender account and managing CC defaults. Parent accounts may be CC recipients but must never become the sender by default.

- Prevent accidental sending to an unintended recipient by clearly showing To and CC on the final in-app review screen.

- Use appropriate consent and account-management practices for a minor using the app.

- Document each provider’s OAuth scopes, consent requirements, API policies, and school/tenant administrator restrictions.

- If the app is later distributed to other families, reassess child privacy, applicable laws, Google verification, and platform store requirements.

# 11. User Interface and Design Requirements

- Clean, uncluttered, student-friendly interface.

- Large touch targets and readable text.

- Minimize typing and the number of screens.

- Use dropdowns, saved defaults, steppers, and camera capture rather than repeated manual entry.

- Show progress clearly, e.g., '2 of 4 pages photographed'.

- Use clear success and error states.

- Do not use unnecessary icons or decorative complexity.

- The normal assignment workflow should be usable without entering Settings.

- Provide accessible labels and screen-reader support where supported by the chosen framework.

- Support portrait orientation; handle landscape assignment pages correctly.

# 12. Error Handling

- No classes configured: direct the user to Settings > Classes & Teachers.

- Class has no teacher email: block submission and explain how to fix it.

- Invalid teacher or CC address: identify the invalid address and allow correction.

- Student email account not connected or provider unsupported: explain the issue and direct the user to connect a supported existing account; never suggest switching to a parent sender account.

- Email-provider authorization revoked/expired: show a reconnect message; preserve the assignment.

- No internet connection: preserve the draft and offer retry when online.

- Page count mismatch: visual and spoken warning; block submission.

- Possible duplicate: identify the page pair and request review.

- Blurry/dark/cut-off page: identify the affected page and offer retake.

- Image processing failure: preserve original image and allow manual review/retake.

- Email too large: explain the issue and offer a safe resolution, such as reducing image size while preserving legibility.

- Provider API quota, throttling, or service error: show a useful message, preserve the draft, and allow later retry.

- App closes during submission: recover the submission state safely and avoid unintended duplicate sends.

# 13. Testing and Acceptance Criteria

The project is not complete until the following scenarios have been implemented and tested as far as the available environment permits.

| Area | Acceptance test |
|---|---|
| Setup | Create student profile; add, edit, archive, and delete classes; add teacher emails; add global and class-specific CC recipients. |
| Recipient logic | Verify teacher is in To; global and class CCs are combined; duplicates are removed; any valid email domain is accepted. |
| Page count | Expected 3/captured 2 blocks sending and speaks the mismatch message; expected 3/captured 4 blocks sending; expected 3/captured 3 passes count validation. |
| Duplicate detection | Same image twice is flagged; same page with modest rotation/lighting change is tested; different pages are not routinely flagged; user can resolve/confirm warnings. |
| Quality checks | Test blurry, dark, overexposed, cropped, and readable images. Thresholds are documented and adjustable. |
| Email | Send a real test email from the student’s connected existing account through each implemented provider to a recipient on a different email domain, with one or more CC recipients and multiple image attachments. |
| Failure handling | Test no internet, revoked OAuth, invalid recipient, provider API/throttling error, and retry. |
| Persistence | Close and reopen the app; verify profile, classes, CC settings, and submission history remain. |
| Privacy | Verify tokens are not stored in plain text and assignment images are not uploaded to third parties. |
| Platform | Build and test on a real Android device and a real iPhone, or document exactly which platform build/test steps remain blocked by available hardware/signing credentials. |

# 14. Required Project Deliverables

Images are stored in app-private storage, are not uploaded to a developer-controlled cloud service, and are protected using the selected platform security approach.

Derived email-attachment images do not overwrite original photographs. Deleting images and deleting history are separately controlled.

Successful submissions retain their original photographs according to the selected retention policy; failed or ambiguous submissions retain images.

The user can export selected assignment photographs as a ZIP with correct page order and a manifest.

The user can export submission history to CSV and PDF, open/save/share the files, and confirm the exports contain the specified metadata without credentials or tokens.

The app does not require teacher verification as a hard blocker in the first release; an unverified address is clearly identified before sending.

The user can explicitly request a verification code/link to a teacher or CC address and confirm it; expired or incorrect codes do not mark the address verified.

A newly added or edited recipient address is syntax-checked; an address edit resets its prior verification state.

- Complete source-code repository with a clear folder structure.

- Working application implementation, not pseudocode.

- Dependency file with pinned or compatible package versions.

- SQLite schema and migration/versioning approach.

- Unit tests for validation, duplicate detection, recipient construction, and email composition.

- Integration tests or documented manual test procedures for every implemented provider adapter (at minimum the provider(s) actually supported in the build).

- Sample/demo data that does not contain real student or teacher information.

- README with setup, running, testing, and troubleshooting instructions.

- Provider-specific setup guides, including Google Cloud/Gmail OAuth and Microsoft Entra app registration/Graph permissions for any implemented integrations.

- Android build and installation guide.

- iOS build and installation guide, including macOS/Xcode/signing requirements where applicable.

- List of any features that cannot be completed in the coding environment and the precise human action needed.

- A short demonstration workflow showing setup, capture, validation, and successful email submission.

# 15. Implementation Rules for the Coding AI

- Start by inspecting the execution environment and stating which deliverables can be built and tested here.

- Choose the most reliable architecture that satisfies iOS and Android support. Explain any departure from a Python-only implementation.

- Do not claim that an iOS or Android app is installable unless you have actually produced and tested the relevant build artifact.

- Build in small, coherent milestones, but continue through implementation rather than stopping after planning.

- Create real source files in the project workspace. Do not provide only code snippets in chat.

- Run unit tests and fix failures. Do not suppress errors merely to make tests pass.

- Use type hints, clear function boundaries, logging that excludes personal data, and meaningful error messages.

- Keep image processing, duplicate detection, validation, database access, email composition, and UI code in separate modules.

- Make duplicate-detection and image-quality thresholds configurable and document how to calibrate them.

- Use secure credential storage and OAuth. Never hardcode secrets.

- Do not add paid services, subscription dependencies, advertising, analytics, or external AI APIs.

- If a requested feature is blocked by platform limitations, explain the limitation and implement the closest safe, working alternative rather than silently omitting it.

- At completion, provide a checklist of implemented, tested, partially implemented, and not-yet-tested items.

## 15.1 Email account data model and sender identity safeguards

Persist the connected provider type, normalized sender email address, provider account identifier where available, authorization status, and secure-token reference. Do not persist passwords or raw tokens in the application database.

A student may connect/change their own existing account. If multiple student accounts are supported, make the active sender explicit and show it on the final review screen. Do not allow a parent/guardian CC address to be mistaken for the sender.

The final review screen must display From (student’s connected address), To (primary teacher and any explicitly configured additional To recipients), and CC (global, class-specific, and per-assignment recipients).

Provider adapters must expose consistent send, authorization-status, reconnect, and error-reporting interfaces while preserving provider-specific diagnostics. Unsupported providers must be clearly marked unsupported rather than silently falling back to another account.

Do not mark an account as supported merely because the address is syntactically valid. Confirm that authorization succeeds and the required send permission is granted. For managed school accounts, surface administrator-approval requirements before the student reaches the assignment workflow.

# 16. Final Definition of Done

| THE PROJECT IS DONE WHEN A user can install the application on a supported iPhone or Android device; complete initial setup with the student’s name, the student’s existing email account, classes, teacher email addresses, and default CC recipients; select a class; enter an assignment name and expected page count; photograph pages; receive page-count, duplicate, and image-quality validation; correct any problems; tap Submit Assignment once; and have the app send the images from the student’s connected existing email account to the teacher with the correct CC recipients, then record and display the sending result. |
|---|

If platform signing, provider OAuth/app approval, school administrator consent, or physical-device access prevents a fully verified release build, the coding AI must still implement the feature, provide the project/build configuration, and identify the exact remaining manual steps. It must not represent an untested build as a completed deployment.

# Appendix A. Recommended Build Order

- Create project skeleton, data model, and unit tests.

- Implement setup/profile/classes/global and class CC configuration.

- Implement local image capture/import abstraction and image-processing pipeline.

- Implement page-count, duplicate, and quality validation.

- Implement assignment review UI and spoken feedback.

- Implement student-owned account connection, provider-specific OAuth/API sending, and automatic delivery with To/CC and image attachments.

- Implement history, retry, and recovery after app restart.
Implement recipient verification, CSV/PDF history export, assignment-image ZIP export, and configurable private image retention.

- Implement and test Android packaging.

- Implement and test iOS packaging and native integrations.

- Run acceptance tests and produce final documentation.
