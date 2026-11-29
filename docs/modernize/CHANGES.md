# Presentation changes in the modernization

One line per behaviour whose presentation changed against `docs/rewrite/PARITY.md` (the
faithful rewrite). The behaviour itself is unchanged unless the line says otherwise. Each line
names the phase that made the change.

## M1: the stage

- **Interface orientation**: the app is portrait-only to the system for its whole life (Info.plist lists portrait only); it turns its own content from device-orientation notifications. Was: the shout was a landscape view controller and the system rotated the interface.
- **Editing to the shout**: the card turns a quarter turn and grows to cover the screen in one interruptible spring while the keyboard goes down. Was: a cross-dissolve to a separate full-screen controller, with a system rotation.
- **Leaving the shout** (back, double-back, turning upright): the same move in reverse; the card settles into Editing and the keyboard returns; double-back pops to Options once the card has settled. Was: rotate to portrait, then cross-dissolve away (with a timed safety net).
- **Turning from one side to the other**: the sign turns a half turn inside the portrait screen (the table shows in the corners mid-turn). Was: a system interface rotation.
- **Interrupting**: turning the phone back mid-move reverses the move from where the paper is; a start during a leave is allowed and reverses it. Was: a new shout was refused until the old one had finished dissolving away.
- **The Editing card**: the card is the sign's own picture, a window onto its middle 3:2 canvas, drawn by the shout's renderer (full texture, `TextFitter.shout` fit, multiply at 0.894). Was: the separate 320x226 preview art with its status-bar band and the 300x206 preview fit, drawn plainly. The fit is still fit-to-box in Editing in both sizing modes.
- **Scroll mode across the move**: the card shows the fitted text; the marquee fades in as the card grows (and out as it shrinks), starting its lead-in when the shout starts. Was: a cross-dissolve to the marquee.
- **The card on the table**: square paper with a soft contact shadow, 16 pt from the screen's sides, centred between the safe area's top and the text bar; it does not move when the keyboard goes down or comes back. Was: edge to edge, positioned from the live keyboard height.
- **Editing text bar**: a system text field (body type, white caret) in a glass capsule on the keyboard, with a round glass back button (`chevron.left`). Was: the 2011 bar, field and back-button bitmaps.
- **Shout controls**: round and capsule glass buttons with SF Symbols (`chevron.left.2` and `chevron.left` in one capsule at the leading end, `square.and.arrow.up` at the trailing end), drawn inside the turned sign and inside the real safe area as mapped onto it; a tap springs them in or out. Was: the 2011 black toolbar art and bitmap buttons, faded over 0.4 s.
- **Export**: the export button expands in place into two labelled glass buttons, "Save to Camera Roll" and "Send in iMessage" (the latter only when the device can send); a tap elsewhere folds them back. Was: the "Export Shout" system action sheet with Cancel.
- **Send in iMessage**: the sign settles back into the Editing card first, then the composer comes up over Editing in portrait with the same picture; closing it leaves Editing with the keyboard up. Was: the composer over the landscape shout, back to the shout.
- **"Saved to Photos"**: a glass capsule near the sign's bottom edge, drawn upright in the turned sign. Was: a dark capsule.
- **Save alerts** (the one-time Photos permission prompt, "Can't Save to Photos", "Couldn't Save"): appear in portrait over the turned sign, as in Camera. Was: in landscape.
- **Covered rule**: only a save in progress and its alert hold the shout when the phone turns upright (then it leaves when the alert closes). Was: also the export sheet and the composer, which no longer cover the shout.
- **Reduce Motion**: starting and leaving cross-fade between the card and the sign (0.25 s) with no movement or rotation; a half turn is immediate; the controls fade. Was: not applied (the system rotation and dissolve ran as usual).
