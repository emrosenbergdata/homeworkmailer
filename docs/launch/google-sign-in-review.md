# Google sign-in review (OAuth verification) — HomeworkMailer

Done in **Google Cloud Console → Google Auth Platform** (older name: "OAuth consent screen"), in the project that holds the HomeworkMailer OAuth clients.

## 1. Branding
| Field | Value |
|---|---|
| App name | `HomeworkMailer` |
| User support email | your Gmail (Google requires your own account or a Google Group here) |
| App logo | `assets/icon/app_icon.png` resized to 120 × 120 (optional; adding one also needs approval) |
| Application home page | `https://duckpebble.com/homeworkmailer/` |
| Privacy policy link | `https://duckpebble.com/homeworkmailer/privacy.html` |
| Terms of service link | leave blank |
| Authorized domains | `duckpebble.com` |
| Developer contact email | `homeworkmailer.app@duckpebble.com` |

## 2. Audience
- User type: **External**
- Publishing status: **In production** (already)

## 3. Data access (scopes)
Only one scope: `https://www.googleapis.com/auth/gmail.send`

**How will the scope be used?** (paste into the justification box)
```
HomeworkMailer lets a student photograph paper homework and email it to their teacher from the student's own Gmail account. The app uses gmail.send for one purpose only: when the student taps "Submit Assignment" (or "Send again"), it sends one email, with the homework photos attached, to the teacher and any CC addresses the student set up. The email must come from the student's own address so the teacher knows who submitted it and can reply.

gmail.send is the narrowest scope that allows this: the app never reads, searches, modifies, or deletes any email, and does not request any read scope. No Google user data leaves the phone except the email the student chooses to send. The app has no servers; it does not store, sell, or share Google user data, and uses no ads or analytics. Access tokens are managed by Google Play services on the device and are never stored by the app.
```

## 4. Demo video (YouTube, "Unlisted")
Record the phone screen (Samsung: swipe down → **Screen recorder**). 2–3 minutes, no sound needed. Use a test Gmail account and made-up names.

1. Open the Google Cloud page showing the OAuth client (or say it in a caption): the app name and Android package `com.emrosenbergdata.homeworkmailer`.
2. Start the app fresh (setup). Show the step where it says it needs permission to send email.
3. Tap **Sign in with Google**. Show the Google account picker and **Google's permission screen** clearly, with the app name HomeworkMailer and the "Send email on your behalf" line. Tap Allow.
4. Add a class with a teacher email you can receive.
5. Tap **Submit an Assignment**, pick the class, take a photo of a page, tap **Submit Assignment**.
6. Show the "Sent" result in the app.
7. Open the receiving inbox (or the Gmail Sent folder) and show the email arrived with the photo attached. This shows exactly what gmail.send is used for.
8. Optional: show Settings → disconnect the account.

Upload to YouTube as **Unlisted**, and paste the link into the verification form.

## 5. Submit
Click **Prepare for verification** / **Submit for verification**. Google emails `homeworkmailer.app@duckpebble.com` with questions (forwarded to your Gmail). Answer from the same thread.

## 6. After Google Play signing is set up
Google Play re-signs the app with its own key. In Play Console → **Test and release → App integrity → App signing**, copy the **SHA-1 of the app signing key**. In Google Cloud → **Clients → Create client → Android**: package `com.emrosenbergdata.homeworkmailer`, that SHA-1. Without this, Gmail sign-in fails for people who install from Google Play.
