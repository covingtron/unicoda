# Unicoda

Render musical notes on a staff with Unicode ♪ and CSS.

```bash
uv pip install unicoda
```

Write ABC notation in treble (the default) or bass clef, in C, G, or B♭, and in 3/4 or 4/4:

```abc
M:3/4
L:1/4
K:Bb bass
D,3/2 E,/ D, | B,,3 |]
w: Si--lent | night
```

The [scale exercise](examples/scale.abc) has [checked-in HTML output](examples/scale.html).
Open the HTML in a browser to review the score. Regenerate it with `mise render-examples`
(or `mise build`); `mise test` checks that it matches the renderer.

## To do

- [ ] Figure out the best way to convey pitch, rhythm, and lyrics to people using screen readers
  or other assistive tools. This may involve asking people who use these tools or have experience
  with accessible music notation. Then update the score markup, ARIA attributes, and rendering
  accordingly.
- [ ] Render barline glyphs at position 17, the right edge of each measure. Place the start-repeat
  glyph at the left edge of the measure it opens.
  - `𝄀` (`U+1D100`), single barline
  - `𝄁` (`U+1D101`), double barline
  - `𝄂` (`U+1D102`), final barline
  - `𝄆` (`U+1D106`), start repeat
  - `𝄇` (`U+1D107`), end repeat
