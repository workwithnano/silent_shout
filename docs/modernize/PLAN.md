# Silent Shout: modernization plan

Issue: https://github.com/workwithnano/silent_shout/issues/5. Branch: `modernize`.
Design decisions: `DESIGN.md` (read it first; it is binding). Progress: `STATE.md`.
The faithful rewrite's documents remain in `docs/rewrite/` and describe the starting point
(`SPEC.md` for behaviour, `STATE.md` for code notes, test helpers and tooling).

## How the work runs

- The main session plans, briefs and reviews. All implementation is by Opus subagents, one
  at a time, one phase per agent. Nano is not asked for design approvals.
- Functionality stays the same: every behaviour in `docs/rewrite/PARITY.md` still exists
  unless `DESIGN.md` changes how it is presented. A phase that changes a behaviour's
  presentation records it in `docs/modernize/CHANGES.md` (one line each).
- Each phase ends with `make build`, `make test` and the full `make test-ui` passing twice,
  a commit, a push, and its `STATE.md` row updated.
- Every transition a phase touches is filmed on the simulator (`simctl io recordVideo`
  inside the sim lane: `make record SCENARIO=...`, `scripts/record.sh`) and reviewed frame by frame by
  the agent: extract frames about 1/30 s apart across the transition and look for cuts,
  jumps, flashes, a frame where two states are both fully visible, and layout pops. A
  transition is not done until its frames are clean. Recordings go to `build/recordings/`
  (gitignored) and to iCloud `Claude/silent-shout-rewrite/modernize/` for Nano.
- Simulator work goes through the Makefile and the sim lane only; one job at a time; cap
  `xcodebuild`. No sleeps, retries or raised timeouts as test fixes.
- The permanent `shout` log category stays and covers the new start and leave steps.
- No uploads, build bumps or App Store Connect changes by agents. The main session uploads
  an internal TestFlight build when the phases are done.

## Phases

### M1. The stage
Editing and the shout become one portrait-locked place (DESIGN "The stage"). Remove the
modal shout controller, `OrientationLock` and every `requestGeometryUpdate`. The card
rotates and grows into the sign and back, driven by device orientation, Done, back and
double-back. Shout controls and export controls are drawn in the rotated space with glass
buttons; the Messages path returns to Editing and presents the composer there. Marquee and
fit rendering unchanged and continuous through the move. The Editing text bar becomes the
glass capsule and back button. Tests rewritten for the new structure; every exit covered
with the phone on its side.

### M2. Options
Art scaled to the screen; system paging, scroll transitions, selection haptics, system page
indicator; the photo print as the Background row's fourth page with its menu (camera disc
removed); glass Help and Next buttons; red callouts for help; live-drawn sizing demos;
the Options-to-Editing matched move of the chosen paper.

### M3. Polish and proof
Whole-app pass: every transition filmed and checked again end to end (launch to first
frame, Options, to Editing, typing, to shout by turn and by Done, both sides, toolbar,
export expand, save note, each exit, composer path, photo pick, relaunch). Reduce Motion
variants. Haptics. Remove unreferenced 2011 chrome from the asset catalog. Screenshots and
docs (`docs/modernize/CHANGES.md` complete, README section, `docs/rewrite/SPEC.md` left as
the record of the faithful version with a pointer to DESIGN.md). Performance check on the
transitions (no dropped-frame hitches in the recording, Instruments not required).

## Resuming

Read `STATE.md`. Start at the first phase not `done`. If it is `in progress`, read its
notes and `git log --oneline -15` first, then brief one Opus subagent with that phase's
text, DESIGN.md and the notes. Never run two phases at once.
