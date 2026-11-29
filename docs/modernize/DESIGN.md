# Silent Shout: modernization design direction

Tracking issue: https://github.com/workwithnano/silent_shout/issues/5
Branch: `modernize` (from `swift-rewrite`, which stays as the faithful rewrite).

Nano's brief: same functionality; smooth everything out; the transitions feel janky; the
custom background button's icon and placement are bad; make it feel modern; no design
approvals needed; it must not look or feel like a generated design.

This document is the design decision record. Implementation agents follow it and do not ask
Nano to choose. Where it is silent, pick the quieter, more native option and note it in
`STATE.md`.

## What the app is

A phone you hold up as a sign. You pick a writing tool, a piece of paper and how the words
behave, type a message, and turn the phone on its side. The 2011 app's character is its
objects: a real pencil, a real index card, torn cardboard, on a dark textured table. That
character stays. What goes is everything that dates it: bitmap chrome, hard cuts, stacked
screens, small art on a big screen.

## Principles

1. **Objects stay, chrome goes native.** The photographic objects (pencil, marker, keyboard,
   notecard, whiteboard, cardboard, the paper textures, the dark table background) are the
   app. Every control around them (buttons, the text bar, the toolbar, labels, page dots)
   becomes a current system control: SF Symbols, system materials and glass as iOS 26 draws
   them, system type. No 2011 bitmap buttons remain on screen.
2. **One continuous space, no screen swaps.** The paper you chose is the same object all the
   way through: it is in the carousel, it becomes the card you type on, it becomes the sign.
   Transitions move and resize that one object. Nothing cross-dissolves between two
   different pictures, and nothing cuts.
3. **Motion is physical and interruptible.** Springs (no fixed-duration ease curves for
   anything a finger or a wrist drives), short, with little or no bounce. Every transition
   can be reversed mid-flight. Nothing blocks touches while it animates.
4. **The app never asks the system to rotate.** See "The stage" below. This removes the
   whole class of rotation jank and the bug in issue #4.
5. **Fill the screen.** Art scales with the screen width (this settles the old Q22). The
   three option rows share the height evenly; objects are large enough to read as objects.
6. **Quiet.** Almost no text. No onboarding, no tips beyond the existing help labels, no
   empty-state essays, no confirmation chatter beyond the existing "Saved to Photos".
7. **Accessible by default.** Reduce Motion replaces movement with short fades. VoiceOver
   labels and adjustable carousels stay. Dynamic Type applies to the few system labels.
   Tap targets are at least 44 pt.

## What "not a generated design" means here (hard rules)

- No gradients as decoration, no glow, no sparkles, no emoji, no mascots.
- No purple, indigo or teal accents. The only accent is the original help-bubble red
  (sample it from `help_bubble-*.png`); everything else is the art, white, and system
  materials over the dark table.
- No card grids, no icon-plus-caption tiles, no rounded rectangles holding things that are
  not physical objects. The papers are papers: square or torn edges as photographed, a soft
  contact shadow, nothing else.
- No added copy: no subtitles, taglines, section headers, tooltips or "Tap to..." hints.
  If a control needs words to be understood, choose a better symbol or placement.
- No custom-drawn icons. Symbols come from SF Symbols at system weights. No redrawn or
  generated illustrations of any kind; the only pictures are the original photographs and
  the user's own photo.
- No novelty motion: no parallax, no confetti, no idle wiggles, no looping attention
  animations. The two sizing demos are the only things that move on their own, because they
  demonstrate what the option does.
- System components are used as the system draws them. Do not restyle glass, tint it, or
  stack blurs.

## The stage: Editing and the shout become one place

The app is **portrait-only as far as the system is concerned**, for its whole life. The
supported-orientation mask never changes, nothing calls `requestGeometryUpdate`, there is
no modal shout controller and no `OrientationLock`. The app rotates its own content, the
way the system Camera does, by listening to device orientation (which already drives the
shout) and transforming views.

- **Editing** shows the paper as a card in the upper part of the screen with the message
  fitted on it live, and the text field above the keyboard.
- **Starting the shout** (turning the phone on its side, or the Done key): the keyboard
  goes down and the same card rotates a quarter turn and grows until the paper covers the
  whole screen, one spring. The message re-fits to the shout's geometry as part of that
  move (the fitted text scales with the card; swap to the shout's own fit at the end
  without a visible jump, or drive both from one progress value). Turned from one side to
  the other, the sign turns a half turn to stay upright.
  From the Done key with the phone upright, the sign appears on its side (landscape right),
  as the original did, inviting the turn.
- **Leaving** (turning upright after having been on its side, back, double-back): the same
  move in reverse; the card settles back into Editing and the keyboard returns. Double-back
  continues into the Options transition without a pause. The existing leave rule
  (`ShoutLeaveRule`) and the covered rule keep their meaning.
- **Shout controls** are drawn by the app inside the rotated sign, so they are upright for
  the person holding it: a floating group of glass buttons at the sign's top edge (double
  back, back, and export at the far end), shown and hidden by a tap, springing in and out.
  They respect the real safe areas as mapped into the rotated space (Dynamic Island side,
  home-indicator side).
- **Export** is no longer a system action sheet (it would appear sideways). The export
  button expands in place into two labelled glass buttons, "Save to Camera Roll" and "Send
  in iMessage" (hidden when the device cannot send), and collapses on a tap elsewhere. Same
  two functions, same names.
- **Send in iMessage** needs the system composer, which only comes in portrait here. So
  choosing it settles the sign back into the Editing card and presents the composer over
  Editing, with the rendered shout attached exactly as before. Cancelling or sending returns
  to Editing. (You have to look at the phone to pick a recipient anyway.)
- **Save to Camera Roll** keeps its "Saved to Photos" note, drawn in the rotated space. The
  one-time system permission alert will appear in portrait; that is accepted, as it is in
  Camera.
- Status bar hidden on the shout, home indicator auto-hidden, screen kept awake, as now.
- The marquee and the fit rendering are unchanged in what they draw. The Core Animation
  marquee must keep running through the transition without restarting.

## Options screen

- Same three rows, same order, same options, same persistence.
- Art scales with the screen width. Each carousel pages with the system's view-aligned
  paging; neighbours are not visible at rest; while dragging, the incoming and outgoing
  objects scale and fade slightly (a scroll transition, subtle). A selection haptic ticks
  when the page settles on a new option. Page dots are the system page indicator.
- **The photo background is a fourth page of the Background row**, not a button beside it.
  With a photo chosen, the page is that photo presented as a paper print (the photo, a thin
  white border, the same contact shadow as the other papers). With none, it is a blank
  white print with a single `camera` symbol centred on it, in the grey of pencil on paper.
  Tapping the print opens a system menu anchored to it: Take Photo (when a camera exists),
  Choose Photo, and, when a photo is set, Remove Photo. Resting on the page with a photo
  selects it as the background; resting on it without one leaves the previous paper
  selected until a photo is chosen. The old camera disc, its 2011 art, the dimming of the
  other papers and "Use Last Photo" all go.
- **Help**: a glass button with `questionmark`, bottom leading. The three labels ("Writing
  Tool", "Background", "Presentation") become small callouts drawn in code in the original
  red with white system type and a pointer toward their row, appearing with a short
  staggered spring and leaving together. Same words, same job.
- **Next**: a prominent glass button with `arrow.right`, bottom trailing.
- **Sizing demos**: the two 40-frame bitmap loops are replaced by the same demonstrations
  drawn live and sharp: the words inside corner brackets growing to fit, and the words
  scrolling through the brackets. Study the original frames (`scale_000NN`,
  `Scroll-Your-Note_000NN`) for timing, wording and proportions; white on the table, same
  loop length. Only the visible page animates.
- **Options to Editing**: the chosen paper lifts from its row and becomes the Editing card
  (a matched move, with the rest of Options fading back), and returns the same way. Not a
  navigation push.

## Editing chrome

- The text bar is a system text field in a glass capsule sitting on the keyboard, with a
  glass back button (`chevron.left`) at its leading end. Clear button, Done key,
  capitalisation and autocorrection as now.
- Nothing else on the screen but the table and the card.

## Art handling

- Original photographs are used as they are, scaled up as needed with high-quality
  interpolation. No upscaling pass, no filters, no regenerated art. Softness on the largest
  phones is accepted in exchange for the objects being authentic.
- Unused 2011 chrome bitmaps leave the asset catalog once nothing references them. The
  `assets/` source archive is never touched.
- The app icon is out of scope.

## Out of scope

New features, new options, new fonts or papers, iPad, localization, store metadata,
monetization, the app icon, renaming anything.
