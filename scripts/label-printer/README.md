# Marklife label editor

Optional visual dashboard editor using the installed `marklife` Home Assistant integration. Printing uses the HA host's Bluetooth, not the browser or phone. No token is stored in these files.

## Deploy

- Install `eigger/hass-marklife` and configure your printer first.
- Copy `editor/` to HA `/config/www/mono-label-editor/`.
- Copy `editor-card.js` to `/config/www/mono-label-editor-card.js` and register `/local/mono-label-editor-card.js?v=15` as a JavaScript module resource.
- Add a card with `type: custom:mono-label-editor` and the configured printer's `device_id`.
- `home-assistant.yaml` contains the optional quick-text helper/script for this installation. Change its device target when deploying elsewhere, then reload scripts and input texts.

Default media is **12 mm across the print head × 30 mm feed length**. At 203 dpi (8 dots/mm), design at 240 × 96 pixels and rotate 90 degrees, producing a 96 × 240 raster. Presets describe geometry, not a guarantee that a cartridge fits your printer. Custom sizes are limited to 6–48 mm across and 10–200 mm feed length; always match the installed cartridge. Gap labels are used; continuous rolls are not enabled here.

Fitted text and icons are rasterized from the same drawing used by the canvas, so their visible positions match the print preview. Text centers using ink bounds rather than font line-height; multiline fitted text is supported. Images retain their aspect ratio on upload and appear on the canvas. Other text, QR and barcode layout views are approximate; **preview** renders through the real server-side imagespec renderer without printing. Output is monochrome. Image uploads accept PNG/JPEG/WebP up to 5 MB and downsample to at most 512 pixels. Images go to the HA server only when previewing/printing. Drafts remain in that browser's local storage; use save/open layout to transfer reusable JSON layouts between devices. Embedded images are included in those files.

## Sources and local adaptations

Vendored imagespec editor: https://github.com/eigger/eigger.github.io (MIT; see vendor license). The pinned upstream revision is recorded in `editor/vendor/UPSTREAM`. Local changes add the Marklife profile, same-origin HA bridge, image upload, cartridge presets, local draft/layout files, theme integration, escaping in element/property rendering, missing inline-property handler export, text centering controls and explicit alignment serialization. The searchable picker bundles all 7,447 icons from `@mdi/svg@7.4.47` locally (Pictogrammers Free License in `editor/icons/LICENSE`); the catalog loads on demand. No icon requests go to a CDN. js-yaml 4.1.0 is vendored from its published npm distribution (license header retained).

The card only calls `marklife.print` for its configured device. It validates dimensions/copies/density, rejects oversized payloads, accepts messages only from its own same-origin frame, and blocks overlapping jobs. No polling or extra daemon is added.

## Verification

Run `node scripts/label-printer/tests/geometry.cjs` for geometry, bounds, explicit serialization and ink-centering regressions. Use preview before printing; element boxes may extend outside the label and are clipped by the final raster. Invalid dimensions and text that cannot fit its own box are still rejected.

## Icons and SVG artwork

Choose **icon**, search by name (or `mdi:` name), then select a result. The same picker is available from an icon’s properties. The full catalog stays local. Pictogrammers, Lucide and Tabler links provide additional SVG sources; respect the chosen library’s license. Use **paste SVG** or **upload image** to import static SVG paths, shapes or text. Scripts, external resources, stylesheets, embedded HTML and active content are rejected. SVG markup is decoded in an isolated image context and rasterized to PNG before it becomes a label element; it is never inserted as page markup. Pasted SVG is limited to 256 KB and the raster to 512 pixels on its longest edge.

## Sticker print margin

The default print margin is 1 mm. A shared geometry calculation uniformly scales and centers the design within that inset, preserving proportions; the editor and exact preview use the same fit. Physical media dimensions remain unchanged. Printing first renders the logical drawing, then sends the fitted raster at rotation zero (the raster is already rotated); the margin is applied exactly once. Set the margin to zero for the original edge-to-edge output, or increase it for a cartridge with less printable space. Browser zoom does not represent physical millimeters on screen.

The white canvas represents the full sticker, matching the exact preview, including blank print margins. Selection overlays are clipped to the fitted design region. Clicking outside that region deselects instead of targeting invisible elements.

The main canvas automatically requests an exact render after edits settle, using preview-only service calls. It displays the same fitted raster as the preview, rotated back for editing; the white rectangle represents the whole sticker, including unprinted margin. Selection overlays remain separate and are not printed.

SVGs rasterize at 512px on the longest edge even when their source viewBox is small. Uploaded artwork preserves transparency, so it does not erase lower layers with an artificial white rectangle. Common presentation styles are normalized to static SVG attributes. Final fitted output is explicitly black/white before both preview and printing. Image and icon load completion schedules a new exact render. Saved layouts include the editor print margin.
