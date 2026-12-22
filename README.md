# Hark

A Mac menu bar app that lets you go back and save sound you have already heard.
It listens in the background, keeps the last 3 hours, and erases the rest.

- Click the menu bar icon, drag back to the moment, and press Save.
- Press ⌃⌥S anywhere to save the usual length without opening anything.
- While listening, drag to skim by ear, hold still to keep listening, and press Start here to begin the clip at what you hear.
- Show all groups clips by day and searches their names.
- Saved clips can be skimmed the same way, skip 15 seconds either way, and have
  their own volume and speed.
- Clips are `.m4a` files in `~/Music/Hark`.
- Hark has no network access. Unsaved sound is deleted when Hark quits.

## Develop

Needs macOS 26 and Xcode 26 or later.

| Command | What it does |
| --- | --- |
| `scripts/run.sh` | Build, then restart the app. Unsaved sound is lost |
| `scripts/setup-worktree.sh` | Prepare a new git worktree; T3 Code runs it for you |
| `scripts/test.sh` | Run the tests; page pictures land in `build/renders` |
| Xcode scheme **Hark Local Tips** | Try tips with no real money; see `docs/tips.md` |
| `scripts/screenshots.sh` | Draw the App Store pictures into `build/app-store` |
| `python3 scripts/build_icon.py` | Redraw the app icon and menu bar icons |
| `xcodegen generate` | Rebuild `Hark.xcodeproj` after editing `project.yml` or adding files |

`docs/app-store.md` has the store listing and release steps. `site/` holds the
help page and privacy policy.

## How it works

`AudioCapture` puts the microphone and a CoreAudio process tap in one private
aggregate device, so both share a clock. `Mixer` folds them to 48 kHz stereo.
`RollingBuffer` writes 30-second lossless files and deletes the old ones.
`ClipExporter` joins the chosen stretch into one AAC file.
