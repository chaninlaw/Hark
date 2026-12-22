# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Working people who already use AI every day. They want to record sound and hand
it to the AI agent they already use, with as little effort as possible.

The owner's own routine: give the clip to NotebookLM, copy the transcript it
produces, and paste that into Gemini.

## Product Purpose

Hark saves sound the user has already heard and gives them an audio file that is
ready to hand to an AI. Success is getting from "I should have recorded that" to
a file inside the AI tool without extra steps.

## Positioning

The user does not have to press record beforehand. Hark keeps a rolling window of
recent sound, so they go back and save after the moment has passed.

## Operating Context

- A native macOS menu bar app (SwiftUI, macOS 26 or later). The Platform field
  says `ios` only because the schema has no macOS value; follow Mac conventions.
- Captures the microphone and sound from the Mac, such as calls.
- Clips leave Hark by dragging a row into another app, or from the clips folder.
- The next tool is the user's choice. NotebookLM and Gemini are known examples.

## Capabilities and Constraints

- Hark hands over audio files. Transcription belongs to the receiving AI and is
  out of scope (decided 2026-12-22).
- Keeps the last 3 hours by default; the user can choose 15 minutes to 3 hours.
- Meant for the Mac App Store. Optional one-time tips (Small, Medium, Large) unlock
  nothing and use in-app purchase. Say "tip" or "support", never "donate".
- No network access and no analytics; macOS handles tip payments. Unsaved sound is deleted when Hark quits.
- Never listens before the user presses "Start listening" once.
- Clips are stereo AAC `.m4a` at 160 kbps. Longer clips step down to as low as
  64 kbps so every file stays under 100 MB.
- Limits of the receiving tools, checked 2026-12-22. Gemini app: 100 MB per file,
  10 minutes of audio in total on the free plan, 3 hours on paid plans.
  NotebookLM: 200 MB per file.

## Brand Commitments

- Name: Hark. Mark: an arrow going back around a sound wave.
- One set of colours across the app and its icon, chosen by the owner.

## Evidence on Hand

- Page pictures from `scripts/test.sh` in `build/renders`; icon in `assets/icon.png`.
- No testimonials, usage numbers or user research exist. Do not invent any.

## Product Principles

1. The file must work in the next tool. Size and format are part of the feature.
2. Fewer steps between hearing something and handing it over.
3. Work with whichever AI the user has; do not tie Hark to one.
4. Sound stays on the Mac until the user moves it.
