# Hark

See README.md for commands and structure.

- `project.yml` is the source of truth. Never hand-edit `Hark.xcodeproj` or `Info.plist`; run `xcodegen generate`.
- Swift 6 mode, no default actor isolation. Audio state is confined to a named serial queue; keep file work off the capture IO queue, which blocks CoreAudio.
- No network access and no analytics. Do not add the network entitlement.
- Never start listening before the user presses "Start listening" once.
- Automatic input avoids Bluetooth microphones on purpose: opening one drops the headset to call quality.
- Colours come from `Theme`; the icon and menu bar glyphs come from `scripts/build_icon.py`.
- After UI changes run `scripts/test.sh` and look at `build/renders`.

## Agent skills

### Issue tracker

Issues live in GitHub Issues, through the `gh` CLI. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default labels, unchanged. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the root. See `docs/agents/domain.md`.
