# English research presentation

Companion to the Chinese TCAS-II manuscript at commit `65bbe7e`; evidence snapshot `a0301a5`.

- `slides.pptx`: editable PowerPoint (native shapes, text, and notes).
- `slides.pdf`: 19-page PDF for reading and presenting.
- `slides.html`: offline browser presentation; use arrow keys, PageUp/PageDown, or fullscreen.
- `build_slides.mjs`: editable source of the slide layouts and content.

## Regenerate

Install Node.js and `pptxgenjs` (`npm install pptxgenjs` in this directory), then run:

```sh
node build_slides.mjs .
libreoffice --headless --convert-to pdf --outdir . slides.pptx
```

The script also writes `slides.json` with the layout primitives.

## Evidence boundaries

The 27.02% native skip rate and 1.341x historical core speedup are tied to the saved native gate projection trace. 1.851x is a controlled BG50 RTL result, 1.328x is an analytical prediction for the current native configuration, and 7.14 to 8.32 Hz is an assumed serial planning scenario. Power is a two-tile post-route SAIF estimate, not a board measurement. The 200 MHz point is timing-closed, not a maximum-frequency claim. Sources and planned experiments are indexed in `../sources.md` and `../experiment_plan.md`.

## Validation

PowerPoint opened and exported successfully with LibreOffice to 19 landscape pages; page montage and the cycle-breakdown slide were inspected. All declared text boxes passed Arial-compatible width and canvas checks.
