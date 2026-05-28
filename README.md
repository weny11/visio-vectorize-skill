# visio-vectorize-skill

Codex/Claude project skill for recreating reference diagrams as pure-vector editable Microsoft Visio `.vsdx` files.

## What It Does

- Converts structured JSON layouts into editable Visio shapes.
- Exports a preview PNG and QA JSON report.
- Validates that the final `.vsdx` contains no embedded source images.
- Supports rectangles, rounded boxes, text, lines, open paths, Bezier curves, polylines, ellipses, cylinders, and matrix grids.

## Recommended Project Install

Copy this folder into a project as:

```text
.claude/skills/visio-vectorize/
```

Then ask Codex/Claude to use `visio-vectorize` for pure-vector diagram recreation.

## Render Command

From the target project root:

```powershell
powershell -ExecutionPolicy Bypass -File .\.claude\skills\visio-vectorize\scripts\render_visio_vector.ps1 `
  -LayoutPath .\my_diagram_layout.json `
  -OutputPath .\output\my_diagram.vsdx `
  -PreviewPath .\output\my_diagram.preview.png
```

## Validate Pure Vector

```powershell
powershell -ExecutionPolicy Bypass -File .\.claude\skills\visio-vectorize\scripts\validate_pure_vector.ps1 `
  -VsdxPath .\output\my_diagram.vsdx
```

Expected result:

```text
Pure-vector check passed
```

## Notes

- Keep `SKILL.md` as the operational instruction source.
- Keep `references/layout-schema.md` in sync when adding element types.
- Do not commit generated `.vsdx`, preview images, source screenshots, or temporary layout experiments unless they are deliberate examples.
