#!/usr/bin/env python3
"""Render a visio-vectorize layout JSON to a CAXA-friendly DXF file.

This intentionally uses only the Python standard library so the skill remains
portable. The output is pure CAD vector geometry: no embedded raster images.
"""

from __future__ import annotations

import argparse
import json
import math
import re
from pathlib import Path


ACI_PALETTE = [
    (1, (255, 0, 0)),
    (2, (255, 255, 0)),
    (3, (0, 255, 0)),
    (4, (0, 255, 255)),
    (5, (0, 0, 255)),
    (6, (255, 0, 255)),
    (7, (0, 0, 0)),
    (8, (128, 128, 128)),
    (9, (192, 192, 192)),
    (30, (255, 128, 0)),
    (140, (0, 128, 0)),
    (150, (0, 160, 90)),
    (170, (0, 96, 192)),
    (190, (60, 140, 220)),
    (250, (64, 64, 64)),
    (251, (96, 96, 96)),
    (252, (128, 128, 128)),
    (253, (160, 160, 160)),
    (254, (220, 220, 220)),
    (255, (255, 255, 255)),
]


def pairs(*items):
    out = []
    for i in range(0, len(items), 2):
        out.append(f"{items[i]}\n{items[i + 1]}")
    return out


class DxfWriter:
    def __init__(self, page_height: float, encoding_name: str = "gbk", acadver: str = "AC1015", no_fill: bool = False, polyline_as_lines: bool = False):
        self.page_height = float(page_height)
        self.encoding_name = encoding_name.lower()
        self.acadver = acadver.upper()
        self.no_fill = no_fill
        self.polyline_as_lines = polyline_as_lines
        self.entities: list[str] = []
        self.counts: dict[str, int] = {}

    def add(self, entity_type: str, chunks: list[str]) -> None:
        self.entities.extend(chunks)
        self.counts[entity_type] = self.counts.get(entity_type, 0) + 1

    def y(self, top_y: float) -> float:
        return self.page_height - float(top_y)

    def xy(self, pt) -> tuple[float, float]:
        return float(pt[0]), self.y(float(pt[1]))

    def box_corners(self, box) -> tuple[float, float, float, float]:
        x, y, w, h = [float(v) for v in box]
        return x, self.y(y + h), x + w, self.y(y)

    def finish(self) -> str:
        codepage = "ANSI_936" if self.encoding_name in {"gbk", "cp936"} else "UTF-8"
        lines: list[str] = []
        lines += pairs(
            0, "SECTION",
            2, "HEADER",
            9, "$ACADVER",
            1, self.acadver,
            9, "$DWGCODEPAGE",
            3, codepage,
            0, "ENDSEC",
        )
        lines += self.tables()
        lines += pairs(0, "SECTION", 2, "ENTITIES")
        lines += self.entities
        lines += pairs(0, "ENDSEC", 0, "EOF")
        return "\n".join(lines) + "\n"

    def tables(self) -> list[str]:
        lines: list[str] = []
        lines += pairs(0, "SECTION", 2, "TABLES")
        lines += pairs(0, "TABLE", 2, "LTYPE", 70, 2)
        lines += pairs(0, "LTYPE", 2, "CONTINUOUS", 70, 0, 3, "Solid line", 72, 65, 73, 0, 40, 0)
        lines += pairs(0, "LTYPE", 2, "DASHED", 70, 0, 3, "Dashed line", 72, 65, 73, 2, 40, 12, 49, 7, 49, -5)
        lines += pairs(0, "ENDTAB")
        lines += pairs(0, "TABLE", 2, "LAYER", 70, 7)
        for name, color, ltype in [
            ("0", 7, "CONTINUOUS"),
            ("FILL", 254, "CONTINUOUS"),
            ("OUTLINE", 7, "CONTINUOUS"),
            ("DASHED", 5, "DASHED"),
            ("WIRE", 7, "CONTINUOUS"),
            ("TEXT", 7, "CONTINUOUS"),
            ("TABLE", 7, "CONTINUOUS"),
        ]:
            lines += pairs(0, "LAYER", 2, name, 70, 0, 62, color, 6, ltype)
        lines += pairs(0, "ENDTAB")
        lines += pairs(0, "TABLE", 2, "STYLE", 70, 1)
        lines += pairs(0, "STYLE", 2, "STANDARD", 70, 0, 40, 0, 41, 1, 50, 0, 71, 0, 42, 2.5, 3, "simhei.ttf", 4, "")
        lines += pairs(0, "ENDTAB")
        lines += pairs(0, "ENDSEC")
        return lines

    def solid_rect(self, box, color) -> None:
        if self.no_fill:
            return
        if is_none_color(color):
            return
        x1, y1, x2, y2 = self.box_corners(box)
        self.add(
            "SOLID",
            pairs(
                0, "SOLID",
                8, "FILL",
                62, color_to_aci(color),
                10, fmt(x1),
                20, fmt(y1),
                30, 0,
                11, fmt(x2),
                21, fmt(y1),
                31, 0,
                12, fmt(x1),
                22, fmt(y2),
                32, 0,
                13, fmt(x2),
                23, fmt(y2),
                33, 0,
            ),
        )

    def lwpolyline(self, points, *, closed=False, color="black", layer="OUTLINE", dash=False, weight=1.0) -> None:
        if self.polyline_as_lines:
            draw_points = list(points)
            for a, b in zip(draw_points, draw_points[1:]):
                self.raw_line(a, b, color=color, layer=layer, dash=dash, weight=weight)
            if closed and len(draw_points) > 2:
                self.raw_line(draw_points[-1], draw_points[0], color=color, layer=layer, dash=dash, weight=weight)
            return
        if self.acadver == "AC1009":
            self.polyline_r12(points, closed=closed, color=color, layer=layer, dash=dash, weight=weight)
            return
        chunks = pairs(
            0, "LWPOLYLINE",
            8, "DASHED" if dash else layer,
            62, color_to_aci(color),
            6, "DASHED" if dash else "CONTINUOUS",
            370, lineweight(weight),
            90, len(points),
            70, 1 if closed else 0,
        )
        for x, y in points:
            chunks += pairs(10, fmt(x), 20, fmt(y))
        self.add("LWPOLYLINE", chunks)

    def polyline_r12(self, points, *, closed=False, color="black", layer="OUTLINE", dash=False, weight=1.0) -> None:
        chunks = pairs(
            0, "POLYLINE",
            8, "DASHED" if dash else layer,
            62, color_to_aci(color),
            6, "DASHED" if dash else "CONTINUOUS",
            66, 1,
            10, 0,
            20, 0,
            30, 0,
            70, 1 if closed else 0,
        )
        for x, y in points:
            chunks += pairs(
                0, "VERTEX",
                8, "DASHED" if dash else layer,
                10, fmt(x),
                20, fmt(y),
                30, 0,
            )
        chunks += pairs(0, "SEQEND")
        self.add("POLYLINE", chunks)

    def raw_line(self, p1, p2, *, color="black", layer="WIRE", dash=False, weight=1.0) -> None:
        x1, y1 = p1
        x2, y2 = p2
        self.add(
            "LINE",
            pairs(
                0, "LINE",
                8, "DASHED" if dash else layer,
                62, color_to_aci(color),
                6, "DASHED" if dash else "CONTINUOUS",
                10, fmt(x1),
                20, fmt(y1),
                30, 0,
                11, fmt(x2),
                21, fmt(y2),
                31, 0,
            ),
        )

    def line(self, p1, p2, *, color="black", dash=False, weight=1.0, end_arrow=False, start_arrow=False) -> None:
        x1, y1 = self.xy(p1)
        x2, y2 = self.xy(p2)
        line_pairs = pairs(
                0, "LINE",
                8, "DASHED" if dash else "WIRE",
                62, color_to_aci(color),
                6, "DASHED" if dash else "CONTINUOUS",
                10, fmt(x1),
                20, fmt(y1),
                30, 0,
                11, fmt(x2),
                21, fmt(y2),
                31, 0,
        )
        if self.acadver != "AC1009":
            line_pairs[8:8] = pairs(370, lineweight(weight))
        self.add("LINE", line_pairs)
        if end_arrow:
            self.arrow((x1, y1), (x2, y2), color=color)
        if start_arrow:
            self.arrow((x2, y2), (x1, y1), color=color)

    def arrow(self, p_from, p_to, *, color="black", size=7.0) -> None:
        x1, y1 = p_from
        x2, y2 = p_to
        dx, dy = x2 - x1, y2 - y1
        length = math.hypot(dx, dy)
        if length < 0.01:
            return
        ux, uy = dx / length, dy / length
        px, py = -uy, ux
        base_x = x2 - ux * size
        base_y = y2 - uy * size
        half = size * 0.42
        pts = [
            (x2, y2),
            (base_x + px * half, base_y + py * half),
            (base_x - px * half, base_y - py * half),
        ]
        self.lwpolyline(pts, closed=True, color=color, layer="WIRE")

    def rect(self, element) -> None:
        box = element["box"]
        self.solid_rect(box, element.get("fill", "none"))
        line = element.get("line", "black")
        if is_none_color(line):
            return
        x1, y1, x2, y2 = self.box_corners(box)
        self.lwpolyline(
            [(x1, y1), (x2, y1), (x2, y2), (x1, y2)],
            closed=True,
            color=line,
            dash=bool(element.get("dash")),
            weight=float(element.get("weight", 1.0)),
            layer="TABLE" if element.get("role") == "table" else "OUTLINE",
        )

    def ellipse(self, element, steps=40) -> None:
        box = element["box"]
        x, y, w, h = [float(v) for v in box]
        cx = x + w / 2
        cy = self.y(y + h / 2)
        rx, ry = w / 2, h / 2
        pts = [(cx + math.cos(t) * rx, cy + math.sin(t) * ry) for t in [2 * math.pi * i / steps for i in range(steps)]]
        self.lwpolyline(
            pts,
            closed=True,
            color=element.get("line", element.get("color", "black")),
            dash=bool(element.get("dash")),
            weight=float(element.get("weight", 1.0)),
        )

    def polyline(self, element) -> None:
        pts = [self.xy(p) for p in element.get("points", [])]
        if len(pts) < 2:
            return
        self.lwpolyline(
            pts,
            closed=bool(element.get("closed", element.get("fill", "none") != "none")),
            color=element.get("line", element.get("color", "black")),
            dash=bool(element.get("dash")),
            weight=float(element.get("weight", 1.0)),
        )

    def bezier(self, element) -> None:
        pts = element.get("points", [])
        if len(pts) < 4:
            self.polyline({"points": pts, "color": element.get("color", "black"), "dash": element.get("dash", False)})
            return
        sampled = []
        p0, p1, p2, p3 = [[float(v) for v in p] for p in pts[:4]]
        for i in range(25):
            t = i / 24
            mt = 1 - t
            x = mt**3 * p0[0] + 3 * mt**2 * t * p1[0] + 3 * mt * t**2 * p2[0] + t**3 * p3[0]
            y = mt**3 * p0[1] + 3 * mt**2 * t * p1[1] + 3 * mt * t**2 * p2[1] + t**3 * p3[1]
            sampled.append(self.xy((x, y)))
        self.lwpolyline(sampled, color=element.get("color", "black"), dash=bool(element.get("dash")), weight=float(element.get("weight", 1.0)), layer="WIRE")
        if element.get("endArrow"):
            self.arrow(sampled[-2], sampled[-1], color=element.get("color", "black"))

    def matrix(self, element) -> None:
        x, y, w, h = [float(v) for v in element["box"]]
        rows = max(1, int(element.get("rows", 1)))
        cols = max(1, int(element.get("cols", 1)))
        self.rect({"box": [x, y, w, h], "fill": element.get("fill", "none"), "line": element.get("line", "black"), "weight": element.get("weight", 0.4)})
        for i in range(1, cols):
            xx = x + w * i / cols
            self.line((xx, y), (xx, y + h), color=element.get("line", "black"), weight=element.get("weight", 0.4))
        for i in range(1, rows):
            yy = y + h * i / rows
            self.line((x, yy), (x + w, yy), color=element.get("line", "black"), weight=element.get("weight", 0.4))

    def text(self, element) -> None:
        text = str(element.get("text", ""))
        if not text:
            return
        x, y, w, h = [float(v) for v in element.get("box", [0, 0, 10, 10])]
        font_size = float(element.get("fontSize", 8.0))
        color = element.get("color", "black")
        align = int(element.get("align", 0))
        lines = text.split("\\n") if "\\n" in text else text.splitlines()
        if not lines:
            lines = [text]
        line_gap = max(font_size * 1.18, h / max(len(lines), 1))
        first_baseline = y + min(h * 0.72, font_size * 1.05)
        for idx, line in enumerate(lines):
            yy = self.y(first_baseline + idx * line_gap)
            if align == 1:
                xx = x + w / 2
                halign = 1
            elif align == 2:
                xx = x + w
                halign = 2
            else:
                xx = x
                halign = 0
            chunks = pairs(
                0, "TEXT",
                8, "TEXT",
                62, color_to_aci(color),
                10, fmt(xx),
                20, fmt(yy),
                30, 0,
                40, fmt(font_size),
                1, dxf_text(line),
                7, "STANDARD",
                50, 0,
                72, halign,
                73, 2,
                11, fmt(xx),
                21, fmt(yy),
                31, 0,
            )
            self.add("TEXT", chunks)


def fmt(value) -> str:
    return f"{float(value):.4f}".rstrip("0").rstrip(".")


def parse_rgb(value) -> tuple[int, int, int] | None:
    if value is None:
        return None
    if isinstance(value, (list, tuple)) and len(value) >= 3:
        return int(value[0]), int(value[1]), int(value[2])
    s = str(value).strip()
    names = {
        "black": (0, 0, 0),
        "white": (255, 255, 255),
        "red": (255, 0, 0),
        "green": (0, 160, 0),
        "blue": (0, 0, 255),
        "gray": (128, 128, 128),
        "grey": (128, 128, 128),
        "orange": (255, 128, 0),
        "titlefill": (255, 248, 220),
        "headerblue": (151, 176, 221),
    }
    if s.lower() in names:
        return names[s.lower()]
    m = re.match(r"RGB\((\d+),\s*(\d+),\s*(\d+)\)", s, re.I)
    if not m:
        return None
    return tuple(int(v) for v in m.groups())


def is_none_color(value) -> bool:
    if value is None:
        return True
    return str(value).strip().lower() in {"none", "transparent", ""}


def color_to_aci(value) -> int:
    if is_none_color(value):
        return 7
    rgb = parse_rgb(value)
    if rgb is None:
        return 7
    best = min(ACI_PALETTE, key=lambda item: sum((rgb[i] - item[1][i]) ** 2 for i in range(3)))
    return best[0]


def lineweight(weight) -> int:
    try:
        w = float(weight)
    except Exception:
        w = 1.0
    return max(0, min(211, int(round(w * 18))))


def dxf_text(value: str) -> str:
    return str(value).replace("\r", "").replace("\n", " ").replace("\\", "\\\\")


def gather_elements(layout: dict) -> list[dict]:
    elements: list[dict] = []

    def add(item):
        if isinstance(item, dict):
            elements.append(item)

    if layout.get("title", {}).get("box"):
        title = layout["title"]
        box = title.get("box", [0, 0, 0, 0])
        if float(box[2]) > 0 and float(box[3]) > 0:
            add({"type": "rect", "box": box, "fill": "headerBlue", "line": "none", "weight": 0, "z": 0})
            add({"type": "text", "box": [box[0], box[1] + 6, box[2], box[3] - 8], "text": title.get("text", ""), "fontSize": 16.8, "bold": True, "align": 1, "z": 1})

    elements.extend(layout.get("elements", []))
    return sorted(elements, key=lambda e: float(e.get("z", 0)))


def render(layout_path: Path, out_path: Path, encoding_name: str, acadver: str, no_fill: bool, polyline_as_lines: bool) -> dict:
    layout = json.loads(layout_path.read_text(encoding="utf-8-sig"))
    page = layout.get("page", {})
    writer = DxfWriter(
        page_height=float(page.get("logicalHeight", 870)),
        encoding_name=encoding_name,
        acadver=acadver,
        no_fill=no_fill,
        polyline_as_lines=polyline_as_lines,
    )

    for element in gather_elements(layout):
        kind = str(element.get("type", "")).lower()
        if kind == "rect":
            writer.rect(element)
        elif kind == "titlebox":
            writer.rect(element)
            writer.text(element)
        elif kind == "text":
            writer.text(element)
        elif kind == "line":
            writer.line(
                element.get("from", [0, 0]),
                element.get("to", [0, 0]),
                color=element.get("color", element.get("line", "black")),
                dash=bool(element.get("dash")),
                weight=element.get("weight", 1.0),
                end_arrow=bool(element.get("endArrow")),
                start_arrow=bool(element.get("startArrow")),
            )
        elif kind == "path":
            pts = element.get("points", [])
            for i in range(len(pts) - 1):
                writer.line(
                    pts[i],
                    pts[i + 1],
                    color=element.get("color", "black"),
                    dash=bool(element.get("dash")),
                    weight=element.get("weight", 1.0),
                    end_arrow=bool(element.get("endArrow") and i == len(pts) - 2),
                    start_arrow=bool(element.get("startArrow") and i == 0),
                )
        elif kind == "polyline":
            writer.polyline(element)
        elif kind == "bezier":
            writer.bezier(element)
        elif kind == "ellipse":
            writer.ellipse(element)
        elif kind == "cylinder":
            writer.rect(element)
            writer.ellipse({"box": [element["box"][0], element["box"][1], element["box"][2], max(4, element["box"][3] * 0.22)], "line": element.get("line", "black"), "weight": element.get("weight", 1.0)})
            writer.ellipse({"box": [element["box"][0], element["box"][1] + element["box"][3] * 0.78, element["box"][2], max(4, element["box"][3] * 0.22)], "line": element.get("line", "black"), "weight": element.get("weight", 1.0)})
        elif kind == "matrix":
            writer.matrix(element)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    text = writer.finish()
    codec = "cp936" if encoding_name.lower() in {"gbk", "cp936"} else "utf-8"
    out_path.write_text(text, encoding=codec, errors="replace")
    qa_path = out_path.with_suffix(out_path.suffix + ".qa.json")
    qa = {
        "layout": str(layout_path),
        "out": str(out_path),
        "encoding": encoding_name,
        "acadver": acadver,
        "noFill": no_fill,
        "polylineAsLines": polyline_as_lines,
        "page": page,
        "entityCounts": writer.counts,
        "totalEntities": sum(writer.counts.values()),
        "pureVector": True,
    }
    qa_path.write_text(json.dumps(qa, ensure_ascii=False, indent=2), encoding="utf-8")
    return qa


def main() -> int:
    parser = argparse.ArgumentParser(description="Render visio-vectorize layout JSON to DXF.")
    parser.add_argument("--layout", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--encoding", choices=["gbk", "utf-8"], default="gbk")
    parser.add_argument("--acadver", choices=["AC1009", "AC1015"], default="AC1015", help="AC1009 is AutoCAD R12 and is usually safest for CAXA import.")
    parser.add_argument("--no-fill", action="store_true", help="Skip SOLID fills for maximum importer compatibility.")
    parser.add_argument("--polyline-as-lines", action="store_true", help="Convert all polylines to simple LINE entities.")
    args = parser.parse_args()
    qa = render(args.layout, args.out, args.encoding, args.acadver, args.no_fill, args.polyline_as_lines)
    print(json.dumps(qa, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
