# Layout Schema

This schema is intentionally compact and tuned for pure-vector Visio redraws of research-framework diagrams.

## Top Level

```json
{
  "page": { "logicalWidth": 1000, "logicalHeight": 1182, "scale": 72 },
  "title": { "box": [x, y, w, h], "text": "..." },
  "leftArrow": {},
  "outlines": [],
  "stages": [],
  "elements": [],
  "feedbackLines": []
}
```

Coordinates use a top-left logical canvas. The renderer converts to Visio inches with:

```text
inch = logical / scale
```

For a tall image, start with `logicalWidth=1000` and scale the source image height proportionally.

## Boxes

All boxes use:

```json
[x, y, width, height]
```

## Stage

```json
{
  "box": [112, 62, 868, 258],
  "titleBox": [362, 72, 376, 38],
  "title": "stage title",
  "blocks": []
}
```

The renderer draws:

- solid blue outer stage rectangle
- pale title box
- connector fan from title to module title boxes
- horizontal arrows between module title boxes

## Block

```json
{
  "titleBox": [165, 150, 198, 38],
  "dashBox": [140, 170, 248, 150],
  "title": "module title",
  "items": ["bullet 1", "bullet 2", "bullet 3"],
  "itemStyles": [
    { "bold": true, "fontSize": 12.2 },
    {},
    { "box": [210, 800, 190, 17] }
  ]
}
```

Bullet items are rendered as separate Visio text shapes. Prefer short item strings. If a bullet must wrap, widen its `dashBox` or reduce the renderer's bullet font size.

`itemStyles` is optional. Use it for high-fidelity redraws when a specific bullet needs bold text, a custom font size, or a custom text box. Each style entry corresponds to the item at the same index.

## Outlines

```json
{ "box": [110, 52, 884, 838], "color": "cyan", "dash": true, "weight": 1.5 }
```

Supported color names in the renderer:

- `headerBlue`
- `arrowBlue`
- `stageBlue`
- `dashBlue`
- `blueDash`
- `cyan`
- `titleFill`
- `red`
- `black`
- `white`

Raw Visio formulas like `RGB(1,2,3)` also work.

## Lines

`feedbackLines` use endpoint pairs:

```json
[[990, 378], [708, 378]]
```

The current renderer draws these as red dashed feedback lines and adds arrows to horizontal feedback lines except the top routing line.

## Freeform Elements

Use `elements` for high-fidelity details that do not fit the stage/block model.

Supported element types:

```json
{ "type": "rect", "box": [x, y, w, h], "fill": "none", "line": "black", "weight": 1.0, "dash": false, "dashPattern": 2, "z": 0 }
{ "type": "ellipse", "box": [x, y, w, h], "fill": "white", "line": "black", "weight": 1.0, "dash": false, "dashPattern": 2, "z": 0 }
{ "type": "cylinder", "box": [x, y, w, h], "fill": "RGB(143,169,215)", "line": "black", "weight": 1.0, "capHeight": 18, "z": 0 }
{ "type": "matrix", "box": [x, y, w, h], "rows": 7, "cols": 8, "fill": "white", "rowFills": ["RGB(1,2,3)"], "line": "black", "weight": 0.55, "z": 0 }
{ "type": "text", "box": [x, y, w, h], "text": "...", "fontSize": 12, "bold": false, "align": 1, "fontKind": "main", "color": "black" }
{ "type": "titlebox", "box": [x, y, w, h], "text": "...", "fontSize": 13, "fill": "titleFill", "line": "black", "weight": 1.35 }
{ "type": "line", "from": [x1, y1], "to": [x2, y2], "color": "black", "weight": 1.0, "startArrow": false, "endArrow": true, "dash": false, "dashPattern": 2, "arrowSize": 2 }
{ "type": "path", "points": [[x1, y1], [x2, y2], [x3, y3]], "color": "black", "weight": 1.0, "startArrow": false, "endArrow": true, "dash": false, "dashPattern": 2, "arrowSize": 2 }
{ "type": "bezier", "points": [[x1, y1], [cx1, cy1], [cx2, cy2], [x2, y2]], "color": "black", "weight": 1.0, "startArrow": false, "endArrow": true, "degree": 3, "arrowSize": 2 }
{ "type": "polyline", "points": [[x1, y1], [x2, y2], [x3, y3]], "fill": "arrowBlue", "line": "black", "weight": 0.6 }
```

`elements` are drawn after stages and before `feedbackLines`. Use them for extra labels, correction lines, overlays, custom arrows, or non-standard geometry while keeping everything pure vector.

Elements support optional `z`. Lower `z` values draw earlier within the `elements` layer.

## QA Report

The renderer writes a `.qa.json` report next to the output by default. It includes:

- layout path
- output path
- preview path
- page size
- shape count
- warning count
- possible text overflow warnings

Use the report to identify text boxes that may need wider coordinates or smaller font sizes.

## Best Practices

- Keep every visible element editable.
- Use separate text objects for bullets and large vertical labels.
- Avoid dense multiline text boxes; they drift across Visio versions.
- Rerender after each JSON edit and inspect the preview PNG.
- Keep a named baseline output after a satisfactory iteration.
