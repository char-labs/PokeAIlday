# HGSS reference audit and corrections

The approved target is reproduction of the HGSS GUI, including spacing and typography, within the existing single 512×384pt popover. Domain rules remain server-owned. Do not launch the macOS app.

1. Compare party, summary, bag and shop references against production components. Record differences in the current reproduction spec.
2. Define shared DS-unit dimensions, palette, lettering and component geometry. Correct compressed bag/shop slots, duplicate chrome and fractional sprite scaling.
3. Align the summary's HP/stat rows and party-card metrics with the reference; retain representative-pet and recovery actions as documented app extensions.
4. Render production components offscreen from tests, using the bundled fonts and sprites. Inspect images without creating an application window. This is component verification, not interactive popover verification.
5. Run focused presentation tests, app build, layout and whitespace checks. Document verified and unverified scope without claiming pixel equality.
