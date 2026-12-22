# App Store

Rules and limits checked 2026-12-23. Paste the fenced text as it is.

## Listing

**Name** (30 characters). Names are unique across the store, so "Hark" may be
taken. The second line is the spare; the app itself can stay "Hark".

```name
Hark
```

```name
Hark: Save What You Heard
```

**Subtitle** (30). No Apple product names: Mewt was refused under 5.2.5 for "macOS" here.

```subtitle
Save sound you already heard
```

**Keywords** (100 bytes)

```keywords
audio,recorder,record,meeting,call,replay,clip,voice,microphone,rewind,lecture,interview,menu bar
```

**Promotional text** (170)

```promo
Something worth keeping was just said, and nobody pressed record. Hark keeps the last 3 hours, so you can go back and save it.
```

**Description** (4000)

```description
Something worth keeping was just said, and nobody pressed record. Go back and save it.

Hark sits in your menu bar and keeps the last 3 hours of sound from your microphone and your computer. When a moment matters, drag back to it and save an audio file. Everything else is erased as new sound arrives.

GO BACK
• Drag along the timeline and listen as you go.
• Press Start here to begin the clip at the sound you hear.
• Save the usual length from anywhere with one shortcut.

FIND THE PART THAT MATTERS
• Saved clips are grouped by day and searchable by name.
• Skim by ear, skip 15 seconds, and play from half to double speed.

READY FOR YOUR NEXT TOOL
• Clips are ordinary M4A files in a folder you choose.
• Drag one into your notes, a message or the AI tool you already use.
• Long clips are kept under 100 MB. Hark does not write transcripts.

PRIVATE
• Hark never listens before you press Start listening, and you can pause at any time.
• Sound stays on your computer. Hark has no network access, account or analytics.
• Unsaved sound is deleted when you quit.

Every feature is free. Optional one-time tips support the developer and unlock nothing.

Tell people before you record them. In many places the law requires everyone's consent.

Requires macOS Tahoe 26 or later.
```

| Field | Value |
| --- | --- |
| Bundle ID | `com.chaninlaw.Hark` |
| Category | Productivity, then Utilities |
| Price | Free, with three optional tips (`docs/tips.md`) |
| App Privacy | Data Not Collected |
| Support URL | `https://hark.nin-070.workers.dev/` |
| Privacy Policy URL | `https://hark.nin-070.workers.dev/privacy.html` |
| Screenshots | `build/app-store/1` to `4`, in order, from `scripts/screenshots.sh` |

`iap-review.png` is only for the tips' own review screenshot. It shows prices,
which 2.3.7 does not allow in store pictures.

## Review notes

Recording is what review will look at hardest (2.5.14: consent and a clear sign
while recording).

```notes
Hark is a menu bar app that keeps a rolling window of recent sound on the Mac so the user can go back and save part of it. It has no Dock icon. No account is needed.

HOW TO TEST
1. Open Hark. A welcome page opens from the menu bar.
2. Click "Start listening" and allow the microphone and system audio. Hark never records before this click.
3. Play any sound or talk for about a minute.
4. Click the menu bar icon, drag back on the timeline, and click Save.
5. The clip appears in the list and in Music/Hark. Click play to hear it.

CONSENT AND INDICATION (2.5.14)
- The welcome page explains continuous listening, how long sound is kept, and tells users to inform people before recording them. Recording starts only when the user clicks "Start listening".
- While recording, the menu bar icon shows the listening mark and the window says "Listening". The icon changes when paused. macOS also shows its own recording indicator.
- Pause is one click in the window, or right-click the icon.

DATA
- Sound never leaves the Mac. The app has no network entitlement.
- Unsaved sound is in the app's sandbox container, is limited to 3 hours at most, and is deleted on quit.

ENTITLEMENTS
- audio-input: records the microphone and system audio.
- assets.music.read-write: saves clips to Music/Hark, the default folder.
- files.user-selected.read-write and bookmarks.app-scope: let the user choose another folder and keep it.

IN-APP PURCHASES
Three optional consumable tips (3.1.1) that unlock nothing. Open Hark, then the gear, then "Leave a tip…".
```

## Release steps

Only the account owner can do the steps in App Store Connect.

1. Put the site online: in Cloudflare, connect the Hark repository to Workers
   Builds as Mewt does, or run `npx wrangler deploy`. Open both URLs above. The
   app links to them, so do this first.
2. App Store Connect > Apps > New App: macOS, English (U.S.), the bundle ID above,
   SKU `hark`.
3. Fill in the listing. Create the three tips from `docs/tips.md`.
4. Answer the age rating questions, App Privacy and the EU trader question.
5. In Xcode: Product > Archive, then Distribute App > App Store Connect.
6. Try the TestFlight build on a Mac that never had Hark: welcome page, both
   permissions, a real call, Save, quit, and one tip with a sandbox account.
7. On the version page choose the build, add the three tips, paste the review
   notes, and submit. First in-app purchases must go with an app version.

For each later upload raise `CURRENT_PROJECT_VERSION` in `project.yml` and run
`xcodegen generate`.
