# Pixel game panel

Scope: the user requested Impeccable-guided replacement of native popover chrome while retaining the HGSS game UI. This is a refinement of the existing visual world, not a replacement of its game screens. Mode: Operate.

## Design and behavior

- Pet-only desktop remains the default. Pet click toggles one game panel; reopening retains existing destination and game state.
- A clear, borderless nonactivating NSPanel replaces SwiftUI popover chrome. No native arrow, rounded window backdrop or system shadow. Dark teal stepped bezel, cream pixel lettering, a small ball mark and a custom close button frame the existing screen.
- Content stays exactly 512×384pt (256×192 DS units at 2×). The shell adds an 8pt bezel, 28pt title bar and 4pt authored pixel shadow: total 532×432pt. No animation is added to the shell.
- Prefer the pet's right side, flip left when necessary, and constrain to the screen's visible frame with an 8pt safety inset. Track pet window movement and display changes. Very small visible areas cannot guarantee the fixed canvas fits; retain size and pin to the visible edge.
- Outside mouse clicks, Escape, the shell close button, app hiding and system sleep dismiss the panel and update the SwiftUI binding. Pet clicks toggle rather than dismiss-and-reopen. Remove event monitors and notification observers on dismissal/disposal. Do not block content navigation, focus or controls.
- Server state/commands and existing battle playback remain authoritative. Dismissal must update `showsStatus` so existing playback cancellation runs. The panel may receive keyboard focus without activating the accessory application.

## Verification

Build the production app without launching it. Test placement for left/right edges, negative-coordinate displays, clamping and tiny visible areas. Render the production shell around existing party/shop components offscreen and inspect the full 532×432 composition with real bundled font/assets. This does not certify live focus, outside-click handling or multi-monitor behavior; those remain manual checks until app launch is authorized.
