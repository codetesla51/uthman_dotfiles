---
name: adaptive-clockwall
description: Design a depth-effect adaptive clock wallpaper or lock screen from a background image and a subject cutout (HTML preview first, then QuickShell QML).
---

# Adaptive clockwall

## Inputs
- Wallpaper, plus a transparent cutout of its subject. A "white" cutout is often just transparency: check the alpha channel first.
- Both must line up pixel for pixel. If the cutout has a pale halo, keep its alpha and take the colours from the wallpaper.

## Layers, back to front
1. Wallpaper or flat fill
2. Date and clock
3. Subject cutout

## Adaptive rule
- Use a real variable font (Google Sans Flex, ROND 100, wdth 40-45, wght 640-760).
- Each digit gets ONE height and is stretched vertically as a whole.
- height = (highest subject point under the digit's full width + tuck) - clock top
- Clamp between a minimum and a maximum height. The minimum keeps digits readable; the tuck (about 50-90 px at 1080p) creates the depth.
- When heights change, glide to them (about 500 ms, ease out).

## Do not
- Do not bend, arch or warp glyphs point by point. It breaks curves and middle bars.
- Do not give one digit different heights across its width.
- Do not call plain transparency "glass". Glass needs a blurred backdrop.

## Design choices (decide per image)
- Read the image first: where the subject rises, where the empty space is, what colours it has.
- Place digit centres so one or two digits tuck behind the subject and the others run long.
- Ink: near-black on light or grey skies, soft white on saturated or dark backgrounds.
- Vary the date's placement: top centre with wide letter spacing, or bottom left as a block.
- Few elements. No extra widgets or decoration unless asked.

## Colour
- Take the palette from the image; add no new hue.
- Saturated flat background (red girl): digits white at about 0.82 opacity, soft shadow tinted with a dark shade of the background (not plain black), date near-black.
- Black and white photo under a light sky (angel): digits and date solid near-black (#0e0e10), no shadow.
- Mid-grey grain (David): near-black digits, faint light glow behind them to lift contrast.
- Test: the time must read at a glance, and the subject stays the most detailed thing on screen.

## Positioning (1920x1080 numbers)
1. Measure the subject: the top edge per column from the cutout's alpha. Note its peaks (angel: wing tip x~690 y~480, head x~1010 y~485).
2. Digit top: a fixed line, y 160-240, with the date above it (angel: date baseline y 112, centred on x 967) or in the bottom-left corner (red girl).
3. Digit centres: put digits 2 and 3 over the peaks so they tuck behind; digits 1 and 4 sit in open sky and run long. Angel: 440, 715, 1125, 1420.
4. The wider gap between digits 2 and 3 replaces the colon.
5. Lowest bottom y 880-930, leaving a margin at the screen edge.
6. Font size 600 px before stretching; sample the outline across about 200 px under each digit; tuck 55-90 px.
These numbers are examples. Re-measure for every new image.

## Process
1. Build a single HTML preview at the wallpaper's size.
2. Screenshot it and look. Check awkward times (11:11, 20:00, 10:57) for readability and collisions.
3. Fix, screenshot again, then show it.
4. After approval, port to QML.

## QML port (Qt 6.7+, QuickShell)
- One `Text` per digit, font axes set with `font.variableAxes`.
- Stretch with a `Scale` transform, origin at `baselineOffset`, yScale = target height / `TextMetrics.tightBoundingRect.height`.
- `Behavior on` the height property for the glide.
- Reload config with `FileView { watchChanges: true; onFileChanged: reload() }`.
- Shadow with `MultiEffect` on a layered parent. It needs a real GPU backend to show up in test renders.
