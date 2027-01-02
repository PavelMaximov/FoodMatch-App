# FoodMatch launch artwork

Source artwork lives in `tool/branding/launch_cherries.svg`. Render the full
700 × 639 viewBox with its alpha mask and Gaussian blur. For SVG renderers
that interpret masks as luminance, use white fills in the mask on an export
copy. Keep the original SVG unchanged.

- The iOS storyboard fits the mark to 29.45% of the shorter side, up to 200 pt.
  Center the transparent artwork in 200 × 183 pt PNGs at 1x, 2x and 3x.
- Use a 114 dp wide logo at xxxhdpi on Android. For API 31 and above, center
  the same export in a transparent 288 dp square for the system splash.
- Keep the cherries on the native launch screen. Flutter then plays the
  animated FoodMatch wordmark with its tagline and progress bar.
- Match the icon background with sRGB #2D2926 in both themes.
