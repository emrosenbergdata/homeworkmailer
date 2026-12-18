# Play Console forms — HomeworkMailer

Answers for Play Console → **Policy and programs → App content**. Each section has its own "Start" button.

## Privacy policy
`https://duckpebble.com/homeworkmailer/privacy.html`

## Ads
**No**, my app does not contain ads.

## App access
**All or some functionality is restricted** → add instructions:
- Name: `Gmail sign-in`
- Username / password: leave blank (not needed)
- Instructions:
```
Sending requires signing in with any Google (Gmail) account during setup. No special test account is needed: use any Gmail account. The app asks Google only for the "send email" permission (gmail.send). To test: complete setup with your name, sign in with Google, add a class with any teacher email you can receive (for example your own), then tap "Submit an Assignment", take a photo of any page, and tap "Submit Assignment".
```

## Content rating (IARC questionnaire)
- Email: `homeworkmailer.app@duckpebble.com`
- Category: **All other app types** (Utility, Productivity, Communication, or Other)
- Violence, fear, sexuality, language, controlled substances, gambling, crude humour: **No** to all.
- "Does the app allow users to interact or exchange content with other users?" → **Yes**. The student sends photos by email to the addresses they enter. (Honest answer; it adds a "Users interact" note, which is fine for 13+.)
- "Does the app share the user's current physical location with other users?" → **No**
- "Does the app allow users to purchase digital goods?" → **No**
- "Does the app contain unrestricted internet access (a web browser)?" → **No**
- "Is the app a web browser or search engine?" → **No**

## Target audience and content
- Target age groups: **13–15, 16–17, 18 and over**. Do **not** tick any group under 13.
- "Could your store listing unintentionally appeal to children?" → **No**. The text is aimed at students 13+ and screenshots show real app screens. Note: the icon is a friendly cartoon envelope; if a reviewer objects, the fix is a plainer icon.
- Appeals to children / Families program: not participating.

## News app
**No**

## Health apps
**No** health features.

## Financial features
**No** financial features.

## Government app
**No**

## Data safety
How Google defines it: data is **collected** when the app sends it off the phone. HomeworkMailer sends the homework email through the Gmail API, so the content of that email leaves the phone. Nothing reaches the developer. We declare it to be safe and honest.

**Overview questions**
- Does your app collect or share any of the required user data types? → **Yes**
- Is all of the user data collected by your app encrypted in transit? → **Yes** (Gmail API uses HTTPS)
- Do you provide a way for users to request that their data is deleted? → **Yes**. Users delete photos and unsent assignments in the app; uninstalling removes everything; sent emails are in their own Gmail.

**Data types: tick these as Collected (not Shared)**

| Category → type | Collected | Shared | Processed ephemerally? | Required or optional | Purpose |
|---|---|---|---|---|---|
| Personal info → Name | Yes | No | No | Required | App functionality |
| Personal info → Email address | Yes | No | No | Required | App functionality |
| Photos and videos → Photos | Yes | No | No | Required | App functionality |
| Messages → Emails | Yes | No | No | Required | App functionality |

Why "not shared": Google's rules say a transfer the user starts themselves, where they expect the data to go to someone else (here: the student taps Submit to email their teacher), is not "sharing".

Everything else (location, contacts, app activity, device IDs, financial, health, audio, files, calendar, web history, diagnostics): **not collected**.
