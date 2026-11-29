# Modernization: what still needs a real phone

No design questions are open; DESIGN.md decides, and STATE.md records the choices made where it
is silent. These need an iPhone in a hand, because the simulator cannot show them:

- **Tap to first frame.** In the simulator the paper's motion is handed to Core Animation 3 to
  27 ms after a tap, Done or turn. Read `shout: paper moving after N ms` in Console.app on a phone
  (docs/release.md) and check the card starts with the keyboard, not after it.
- **The keyboard on Done.** In UI tests the software keyboard starts down before the app receives
  the Return key (XCUITest types as a hardware keyboard), so the films show the keyboard leading.
  With a finger on the Return key it should start with the paper.
- **The first Next after a launch.** The first keyboard of a process is slow to come up (0.1 to
  0.5 s in the simulator even after the launch-time warm-up); the paper moves meanwhile, but the
  keyboard and text bar arrive after it lands. Check how long on a phone.
- **Half turn.** The sign grows to about 2.2 times half way round to keep the screen covered.
  Judge whether that zoom reads well with the phone actually turning in the hand (the simulator
  freezes while it rotates its own frame).
- **The keyboard going back to Options.** In the films it is gone within one recorded frame
  (on Done it slides down as usual). Check that it slides down on a phone.
- **Haptics.** The selection tick on the carousels, the light taps when the sign lands and when
  the card settles back, and the success with "Saved to Photos".
- **Frame pacing on ProMotion.** The keyframes are sampled at 120 per second; check for steps at
  120 Hz in the hand-off and the half turn.
- **VoiceOver.** Touch exploration of the turned controls, the adjustable rows, the print's menu,
  Options hidden while Editing is up.
- **Hardware keyboard.** With a hardware keyboard attached the software keyboard never comes up;
  the card still rests where it would sit above the software keyboard (its remembered height).
- **Launch.** The launch screen and the first frame show the same table; check on a phone that
  nothing shifts (the launch image is centred at its own size on every screen size).
- **375 and 440 pt screens.** Layout was checked by the layout unit tests at 375, 402 and 440 pt
  and filmed only at 402 pt (the shared simulator lane provides one device).
