# Email providers

How HomeworkMailer sends email (spec §2.2, §7, §10). Status of each provider:

| Provider | Status |
|---|---|
| Personal Gmail | **Implemented and tested** on Android (Samsung Galaxy S24+) |
| Google Workspace (school Google accounts) | Uses the same Gmail code; **not tested**. Works only if the school allows third-party apps |
| Outlook / Microsoft 365 | **Not supported yet** (planned, behind the same `EmailProvider` interface) |
| Other providers, SMTP | **Not supported** |

## Gmail

**Code:** `lib/email/gmail_provider.dart` (sign-in, permission), `lib/email/gmail_api.dart` (the send request).

**Permission (OAuth scope):** only `https://www.googleapis.com/auth/gmail.send`. The app can send mail as the student but cannot read, change, or delete any mail. Google classes this as a *sensitive* scope, not a *restricted* one, so Google's verification is free and doesn't need a paid security assessment.

**Sign-in and tokens:** Google sign-in for Flutter (`google_sign_in` 7), which on Android uses Credential Manager and Google Play services. The student signs in on Google's own screen. The app never sees the password and stores no access or refresh token: Google Play services keeps them, and the app asks it for a short-lived access token each time it sends. The database stores only the provider, the sender address, and Google's account id (`email_accounts` table). On iOS (not built yet), the same package keeps tokens in the Keychain.

**App registration (Google Cloud project "HomeworkMailer"):**
- Gmail API enabled.
- OAuth consent screen: External; scope `gmail.send`.
- Android OAuth client: package `com.emrosenbergdata.homeworkmailer` plus the SHA-1 of the signing key. Each signing key needs its own entry: the debug key on the development PC, and later the release / Play Store key.
- Web OAuth client: its **client id** is in `lib/email/google_config.dart` (Android sign-in needs it). The **client secret is never put in the app or the repository**.

**Consent and limits:**
- **Testing mode:** only the listed test users can sign in, and Google may ask them to sign in again about every 7 days.
- **Production, unverified:** up to 100 users, and Google shows an "unverified app" warning on the sign-in screen.
- **Verified:** no user cap and no warning. See the Google verification backlog.
- There is no fee per user or per email. Gmail's normal sending limits per account apply: about 500 recipients a day for personal Gmail.

**School (Workspace) accounts:** an administrator may block third-party apps or particular scopes. Sign-in then fails or the permission is refused, and the app tells the student to ask the school's IT administrator to approve HomeworkMailer.

**Message:** standard MIME (`lib/email/email_message.dart`):
- From: the student, with their name.
- To: the teacher.
- CC: the parents.
- Subject: `Class – Assignment – Student`.
- Body: a short note.
- Attachments: the original JPEG photos in page order, named like `Chemistry_Lab_3_Page_01.jpg`.

It's uploaded with `POST https://gmail.googleapis.com/upload/gmail/v1/users/me/messages/send?uploadType=media`. Gmail allows 35 MB per upload; the app refuses to send more than 24 MB of photos (Gmail's attachment limit is 25 MB) and asks the student to retake large pages.

## Preventing duplicate emails, and retries

Code: `lib/email/submission_sender.dart`, `SubmissionRepository.beginSending`.

1. Tapping Submit changes the assignment's status to **Sending** in a single database update that only succeeds from Draft, Ready, or Failed. A second tap, or a second screen, finds it already Sending or Sent and does nothing.
2. **Certainly not sent:** some failures mean the email certainly wasn't sent: no internet (checked just before sending), Gmail rejected the request (401, 403, 400, 413), Gmail had a temporary error (5xx, 429), or the connection never opened.
   - Temporary Gmail errors are retried automatically **at most twice** (after 3 s, then 10 s).
   - Everything else becomes **Failed**, with a plain-language reason and a **Retry Sending** button.
   - An expired token is refreshed once automatically. That's safe because Gmail rejected the first request.
3. **Uncertain:** the outcome can't be known when the connection drops or times out after the email was handed to Gmail, or when the app was closed mid-send (detected at the next start).
   - The status becomes **Needs attention**. Nothing is resent automatically.
   - The student is told to look in Gmail's Sent folder, then choose **"It's in Sent"** (marked Sent with no Gmail id) or **"Send again"**.
   - Each message carries a unique `Message-ID` header, so the copy in Sent can be matched.
4. Success is recorded only when Gmail returns a message id. The app then says "Gmail accepted the message for sending". It never claims the teacher received or read it.
5. Photos are never deleted by sending. Retention rules are a later milestone.

## Sending again (the teacher lost it)

From **Sent Assignments → an assignment → Send again**, after a confirmation box that shows when it was first sent, To, CC, and that the teacher will get a second copy.

- It goes to the **same To/CC as the first send** (stored with the assignment), even if class settings have changed since.
- The subject starts with **"Resent:"**, and the body says it's being sent again and when it was first sent. Each resend has a new `Message-ID`.
- A `resending` flag, set by a single guarded database update, stops two resends from running at once. Retries follow the same rules as a first send.
- The assignment stays **Sent** whatever happens. A failed resend is only reported, and the student can try again.
- Every accepted send, first or resend, is recorded in the `send_log` table, and the history shows them all.

**Logs:** the stored failure reason (`last_error`) is a short code such as `offline` or `rateLimited`. No addresses, names, or tokens are logged or stored with it.
