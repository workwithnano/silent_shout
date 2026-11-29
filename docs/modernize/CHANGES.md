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

## M2: Options

- **Options layout**: the 2011 art scales with the screen width (84% of it, or less if the three rows would not fit) and the three rows share the height above the buttons evenly, art and page indicator centred in each slot. Was: art at its own 200x100 point size, 139 pt blocks spread over the height.
- **Carousels**: system view-aligned paging, one page per swipe, screen-wide pages; incoming and outgoing objects scale (to 92%) and fade (to 60%) while the row moves (fade only with Reduce Motion); a selection haptic when the row comes to rest on a different page. The choice is still stored live at 50% of the way. Was: plain paging, no transition, no haptic.
- **Page dots**: the system page indicator (`UIPageControl`); tapping beside the lit dot moves one page. Was: drawn dots, not tappable (as in 1.0.1, whose control was not connected).
- **Photo background**: the Background row's fourth page, a print. With a photo: the photo aspect-filled inside a thin white border with a soft contact shadow; without: a blank print with a `camera` symbol in pencil grey. Tapping it opens a system menu anchored to it: Take Photo (with a camera), Choose Photo, Remove Photo (when one is stored). Resting on it with a photo selects the photo; without one the previous paper stays selected; swiping to a paper selects the paper and keeps the photo; Remove Photo deletes the stored file and returns the row to the last paper; a relaunch with the photo in use rests on page four. Was: a camera disc (2011 art) in the cardboard page's margin, a "Background Photo" popover with "Use Last Photo", the papers dimmed and a ringed thumbnail while the photo was in use.
- **Remove Photo** is new as a presentation of an existing state (deleting the stored photo); the stored file, its downscaling and the missing-file fallback are unchanged.
- **Help**: a round glass `questionmark` button at the bottom leading corner, shown as a prominent (white) glass button while help is on; the three labels are red callouts drawn in code (the bubbles' red, sampled), white system type, a pointer to each row's object; they spring in staggered and fade out together; touches pass through. Was: the 2011 help button and bubble bitmaps, a 0.5 s fade.
- **Next**: a prominent (white) glass `arrow.right` button at the bottom trailing corner. Was: the 2011 blue arrow bitmap.
- **Sizing demos**: drawn live at display rate and sharp ("Scale your note" typed into corner brackets and re-fitted, "Scroll your note" scrolling through them), same wording, timing (5 s loop, the original's typing frames) and proportions, in Avenir Light; only the page the row rests on moves; Reduce Motion shows a still. Was: two 40-frame 8 fps bitmap loops, always running.
- **Options to Editing**: no navigation push. The chosen paper lifts out of the Background row and becomes the Editing card: one frame moves and resizes from the photographed paper to the card while the photograph and the card's picture cross-blend in it; Options fades back (and scales to 97%) as the text bar and keyboard arrive; back reverses it and the paper lands in its row. Reduce Motion: a short cross-fade. A drag from Editing's leading edge also goes back (not interactive). Was: the navigation stack's push and pop, and its interactive back swipe.
- **Double-back to Options**: the sign turns and shrinks straight into its place in the Background row in one move (the leave and the hand-off run together). Was: the sign settled into the card, then Editing popped.

## M3: polish and proof

### Launch
- **Launch screen**: the table itself (the original `bkgrnd_main` art with mirrored copies alternating, built into one `table` image) centred on the screen, which the app's first frame draws in exactly the same place, so only the objects appear. Was: the 2011 launch poster (a speech-bubble logo on a grey band), cut to the Options screen.

### Options
- **Sizing demo**: a demo that stops (its page swiped away, or Options fading back behind the paper) holds the frame it was on and carries on from it. Was: it snapped to its still picture.
- **Help and Next**: 16 pt from the safe area's sides (was 20), the same margin as the Editing card and the text bar.
- **The photo print**: drawn once as a bitmap shared with the hand-off: a 3:2 picture inside a 3.5-unit border of warm paper white, with a soft two-part contact shadow cast down and a little to the right (as the light falls on the photographed papers). With a photo, the picture is cropped exactly as the Editing card crops it (the shout's canvas), so lifting it never re-frames the photo. Blank, the picture area is the unexposed paper, a touch greyer than the border, with the `camera` symbol. Was: a flat warm-white rectangle with an inset border, the photo cropped to the print's own frame.

### Options to Editing
- **The paper moves on Core Animation**: the hand-off, starting and leaving the shout, and half turns are handed to the render server as one sampled spring, so the paper starts on the frame after the tap even while the keyboard's own work holds the main thread (it used to wait 0.1 to 0.2 s, and the keyboard moved first). Same springs, same paths.
- **From the blank print**: the print fades where it lies and the card (the paper still selected) fades in where it rests. Was: the blank print moved and turned into lined paper.
- **The photo print**: the print's picture area becomes the card (same crop), and its border fades as it grows. Was: the photo re-framed during the move.
- **Landing in Options**: the row's photograph comes back the moment the paper has landed, about 0.9 s after the tap. Was: up to 1.8 s, during which the edge swipe and the sizing demo waited.
- **Double-back**: the row's picture (the stack's other sheets) only blends in once the sign has shrunk to the card's size. Was: the outer sheets showed faintly beside the still-large sign for a few frames.

### Editing
- **Keyboard**: it goes down or comes up one frame after the paper starts to move, and the first keyboard of a launch is loaded behind the launch screen. Was: the keyboard moved first and the card followed 0.1 to 0.2 s later (half a second on the first Next).
- **Typing**: each keystroke redraws the card at the card's own resolution at once, and the full-size picture follows when typing pauses (a quarter of a second); the fit is found by halving instead of stepping. Same picture. Was: the full-size sign re-rendered on every keystroke (about 40 ms for a long message in the simulator).
- **Scroll mode**: the card shows the marquee's line held at its start position, the honest preview of the mode; starting the shout lets it run, and it keeps running on the card after a leave until the message changes. Was: the card showed the fitted text, and the marquee faded in over it during the move (both partly visible mid-move).

### The shout
- **Half turn**: the sign grows during the turn just enough to keep covering the whole screen (up to about 2.2 times half way round) and is back to the screen's size on the other side; the controls fade out for the turn and back once it has settled, and the status bar stays hidden through it. Was: the table showed in the corners mid-turn, the controls turned with the sign, and the status bar came back for the turn.
- **Leaving by a button**: the controls go in the frame the move starts. Was: a 0.12 s fade that left the glass rim drawn for a frame or two.
- **Haptics**: a light tap as the sign lands over the screen and as the card settles back in Editing, and a success tap with "Saved to Photos" (the carousel's selection tick is unchanged). All follow the system's haptics setting.

### Reduce Motion
- **Half turn**: a 0.25 s cross-fade between the two sides, the new side fading in over the old. Was: immediate.
- **Start and leave**: the sign fades in and out over the card, which stays opaque underneath. Was: the card and the sign cross-faded, so the table showed through half way.
- **Everything else** keeps M1 and M2's fades (start and leave, hand-off, double-back, callouts, controls, rows without the scale).
