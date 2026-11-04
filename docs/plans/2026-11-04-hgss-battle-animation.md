# Battle animation implementation

1. Add backward-compatible, response-only server presentation events and receipt tests.
2. Decode the metadata separately from canonical saves; publish each command's presentation once.
3. Add JSON animation profiles, a deterministic frame timeline and HGSS battle scene with attack, hit, HP, capture, recovery and faint phases.
4. Connect the scene and command controls, cancel playback on navigation/dismissal and honor Reduce Motion.
5. Verify the timeline and offscreen component rendering, backend contract, app build and documented fidelity boundaries.

Spec: [HGSS battle animation](../specs/2026-11-04-hgss-battle-animation.md).

Implemented and checked: API tests 29, macOS tests 44, OpenAPI lint, repository layout and app build passed. Offscreen impact/recovery/wing frames and a 512×384 GIF preview were exported. The production app was not launched; interactive playback and frame-for-frame ROM fidelity were not verified. Level-up learnsets and type/stage battle rules are a subsequent scope requested during this implementation and are tracked separately.
