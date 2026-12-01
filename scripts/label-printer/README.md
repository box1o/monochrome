# Marklife label editor

Optional visual dashboard editor using the installed `marklife` Home Assistant integration. Printing uses the HA host's Bluetooth, not the browser or phone. No token is stored in these files.

## Deploy

- Install `eigger/hass-marklife` and configure your printer first.
- Copy `editor/` to HA `/config/www/mono-label-editor/`.
- Copy `editor-card.js` to `/config/www/mono-label-editor-card.js` and register `/local/mono-label-editor-card.js?v=7` as a JavaScript module resource.
- Add a card with `type: custom:mono-label-editor` and the configured printer's `device_id`.
- `home-assistant.yaml` contains the optional quick-text helper/script for this installation. Change its device target when deploying elsewhere, then reload scripts and input texts.

Default media is **12 mm across the print head × 30 mm feed length**. At 203 dpi (8 dots/mm), design at 240 × 96 pixels and rotate 90 degrees, producing a 96 × 240 raster. Presets describe geometry, not a guarantee that a cartridge fits your printer. Custom sizes are limited to 6–48 mm across and 10–200 mm feed length; always match the installed cartridge. Gap labels are used; continuous rolls are not enabled here.

Fitted text and icons are rasterized from the same drawing used by the canvas, so their visible positions match the print preview. Text centers using ink bounds rather than font line-height; multiline fitted text is supported. Images retain their aspect ratio on upload and appear on the canvas. Other text, QR and barcode layout views are approximate; **preview** renders through the real server-side imagespec renderer without printing. Output is monochrome. Image uploads accept PNG/JPEG/WebP up to 5 MB and downsample to at most 512 pixels. Images go to the HA server only when previewing/printing. Drafts remain in that browser's local storage; use save/open layout to transfer reusable JSON layouts between devices. Embedded images are included in those files.

## Sources and local adaptations

Vendored imagespec editor: https://github.com/eigger/eigger.github.io (MIT; see vendor license). The pinned upstream revision is recorded in `editor/vendor/UPSTREAM`. Local changes add the Marklife profile, same-origin HA bridge, image upload, cartridge presets, local draft/layout files, theme integration, escaping in element/property rendering, missing inline-property handler export, text centering controls and explicit alignment serialization. The editor's MDI previews fetch SVGs from the pinned `@mdi/svg@7.4.47` npm package on jsDelivr; no label content is sent there. js-yaml 4.1.0 is vendored from its published npm distribution (license header retained).

The card only calls `marklife.print` for its configured device. It validates dimensions/copies/density, rejects oversized payloads, accepts messages only from its own same-origin frame, and blocks overlapping jobs. No polling or extra daemon is added.

## Verification

Run `node scripts/label-printer/tests/geometry.cjs` for geometry, bounds, explicit serialization and ink-centering regressions. Use preview before printing; out-of-bounds elements and text that cannot fit are rejected.
