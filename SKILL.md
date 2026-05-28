---
name: visio-vectorize
description: Create pure-vector editable Microsoft Visio diagrams from source images, screenshots, flowcharts, framework figures, or structured JSON layouts. Use when Codex needs to reproduce a diagram as editable .vsdx shapes, lines, arrows, dashed frames, text boxes, and grouped layout components without embedding the source image.
---

# Visio Vectorize

## Goal

Produce a pure-vector `.vsdx` diagram from a visual reference or a structured layout. The final Visio page must contain editable Visio shapes and text only; do not embed the source image in the deliverable.

## Workflow

1. Understand the reference image or user-provided layout.
2. Create or update a JSON layout file with page size, component coordinates, text, lines, frames, and styles.
3. Render the JSON layout with `scripts/render_visio_vector.ps1`.
4. Export a preview PNG from Visio.
5. Inspect the preview and `.qa.json` report, adjust only JSON coordinates/styles where possible, and rerender.
6. Verify the `.vsdx` has no embedded page images.

## Rendering Command

From the project root:

```powershell
powershell -ExecutionPolicy Bypass -File .\.claude\skills\visio-vectorize\scripts\render_visio_vector.ps1 `
  -LayoutPath .\flow_v4_layout.json `
  -OutputPath .\output\diagram_pure_vector.vsdx
```

The script also exports a `.preview.png` unless `-PreviewPath` is specified.
It also writes a `.qa.json` report unless `-QaPath` is specified.

## Layout Pattern

Use `assets/vertical-research-framework.flow-v4.json` as the working template for tall research-framework figures with:

- top blue title strip
- left vertical quality/progression arrow
- stacked major stages
- three child modules per stage
- dashed blue module frames
- black hierarchy connectors
- red dashed feedback lines

Use `assets/blank-layout-template.json` for a new diagram with a similar stage/module structure.

For schema details, read `references/layout-schema.md`.

## New Diagram Procedure

For another image:

1. Inspect the image and identify its canvas ratio, major groups, title boxes, module boxes, labels, and arrows.
2. Copy `assets/blank-layout-template.json` or the closest existing template to the project root.
3. Rename it, for example `my_diagram_layout.json`.
4. Edit only the JSON first: page size, title text, stage boxes, module title boxes, dashed boxes, bullet items, outlines, and feedback lines.
5. Render with `scripts/render_visio_vector.ps1`.
6. Inspect the preview PNG and iterate on JSON coordinates.
7. Run `scripts/validate_pure_vector.ps1` before delivering.

Do not start by writing a one-off drawing script unless the diagram type cannot fit the current layout schema.

## Fidelity Controls

Use `itemStyles` on a block when the source image has local text emphasis or one bullet needs a different position:

```json
"itemStyles": [
  { "bold": true, "fontSize": 12.2 },
  {},
  { "box": [210, 800, 190, 17] }
]
```

Each entry maps to the bullet at the same index. Prefer `itemStyles` over multiline rich text because Visio text-run formatting drifts more across versions.

Use `elements` for high-fidelity exceptions that do not fit the stage/block model. Elements support `z`, `dashPattern`, `arrowSize`, and custom titlebox styling. See `references/layout-schema.md` before adding many freeform elements.

## Current Project Example

The current optimized Flow V4 layout lives at:

```text
flow_v4_layout.json
```

Render it with:

```powershell
powershell -ExecutionPolicy Bypass -File .\.claude\skills\visio-vectorize\scripts\render_visio_vector.ps1 `
  -LayoutPath .\flow_v4_layout.json `
  -OutputPath .\output\flow_v4_pure_vector.vsdx `
  -PreviewPath .\output\flow_v4_pure_vector.preview.png
```

## Pure Vector Rules

- Do not insert/import the source image into the final page.
- Draw every title, bullet, frame, line, arrow, and polygon as a Visio object.
- Draw each bullet line as an independent text object to avoid Visio automatic wrapping drift.
- Keep the JSON layout as the source of truth; use the renderer as a deterministic output step.
- If a temporary reference image is used for visual calibration, remove it before final export.

## Validation

After rendering, run:

```powershell
powershell -ExecutionPolicy Bypass -File .\.claude\skills\visio-vectorize\scripts\validate_pure_vector.ps1 `
  -VsdxPath .\output\diagram_pure_vector.vsdx
```

Expected: `Pure-vector check passed`. `docProps/thumbnail.emf` may appear; it is an Office-generated thumbnail, not embedded page content.

Also inspect the preview PNG for:

- no text overlap
- no dashed frames crossing into adjacent stages
- lines/arrows connect to intended boxes
- page content is not cropped
- source image is not visible

Inspect the QA report for `possible_text_overflow` warnings. Treat them as hints: widen the text box, lower the font size, or add an `itemStyles.box` override when the preview confirms a problem.
