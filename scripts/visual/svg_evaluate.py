#!/usr/bin/env python3
"""
SVG icon evaluator.

Measures rendered geometry (bounding box, occupancy, ink area, centroid,
and negative space) and reports declared SVG stroke widths.

Dependency:
    python -m pip install cairosvg pillow

Usage:
    python svg_evaluate.py icon.svg
    python svg_evaluate.py icon.svg --json report.json
    python svg_evaluate.py icon.svg --scale 48
    python svg_evaluate.py assets/icons/ --json reports/

Notes:
- Rendered measurements include visible strokes, fills, opacity, and transforms
  as interpreted by CairoSVG.
- Stroke-width reporting inspects SVG attributes and inline styles. It reports
  declared widths, not a full geometric reconstruction of transformed strokes.
- CSS in external stylesheets, <use> references, and complex cascading rules
  may affect rendered output without being fully reflected in stroke metadata.
"""

from __future__ import annotations

import argparse
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path
from statistics import mean, pstdev
from typing import Any
import xml.etree.ElementTree as ET

try:
    import cairosvg
    from PIL import Image
except ImportError as exc:
    print(
        "Missing dependency. Install with:\n"
        "  python -m pip install cairosvg pillow",
        file=sys.stderr,
    )
    raise SystemExit(2) from exc


SVG_NS = "{http://www.w3.org/2000/svg}"
INK_THRESHOLD = 1  # alpha > 1/255 counts as visible


def local_name(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def parse_style(style: str | None) -> dict[str, str]:
    result: dict[str, str] = {}
    if not style:
        return result
    for declaration in style.split(";"):
        if ":" in declaration:
            key, value = declaration.split(":", 1)
            result[key.strip().lower()] = value.strip()
    return result


def parse_length(value: str | None) -> float | None:
    """Parse a plain SVG numeric length or px length."""
    if value is None:
        return None
    match = re.fullmatch(
        r"\s*([+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?)\s*(px)?\s*",
        value,
    )
    if not match:
        return None
    try:
        return float(match.group(1))
    except ValueError:
        return None


def get_viewbox(root: ET.Element) -> tuple[float, float, float, float]:
    raw = root.get("viewBox") or root.get("viewbox")
    if raw:
        values = [float(v) for v in re.split(r"[\s,]+", raw.strip()) if v]
        if len(values) == 4 and values[2] > 0 and values[3] > 0:
            return tuple(values)  # type: ignore[return-value]

    width = parse_length(root.get("width"))
    height = parse_length(root.get("height"))
    if width and height and width > 0 and height > 0:
        return (0.0, 0.0, width, height)

    raise ValueError("SVG needs a valid viewBox or numeric width and height.")


def collect_stroke_metadata(root: ET.Element, grid_scale: float) -> dict[str, Any]:
    widths: list[float] = []
    counts: Counter[str] = Counter()
    unsupported: list[str] = []

    for element in root.iter():
        style = parse_style(element.get("style"))
        stroke = style.get("stroke", element.get("stroke"))
        width_raw = style.get("stroke-width", element.get("stroke-width"))

        # A stroke can be inherited from a parent, so count explicit widths
        # independently of whether this exact element declares its stroke.
        if width_raw is not None:
            width = parse_length(width_raw)
            if width is not None and width >= 0:
                widths.append(width)
            else:
                unsupported.append(width_raw)

        if stroke and stroke.strip().lower() not in ("none", "transparent"):
            counts[local_name(element.tag)] += 1

    if not widths:
        return {
            "declared_stroke_widths": [],
            "stroke_width_mean": None,
            "stroke_width_stddev": None,
            "stroke_width_cv": None,
            "stroke_width_mean_over_grid": None,
            "elements_with_explicit_stroke": dict(counts),
            "unsupported_stroke_width_values": unsupported,
            "note": "No explicit numeric stroke-width declarations found.",
        }

    avg = mean(widths)
    sd = pstdev(widths) if len(widths) > 1 else 0.0
    return {
        "declared_stroke_widths": widths,
        "stroke_width_mean": avg,
        "stroke_width_stddev": sd,
        "stroke_width_cv": (sd / avg) if avg else None,
        "stroke_width_mean_over_grid": avg / grid_scale,
        "elements_with_explicit_stroke": dict(counts),
        "unsupported_stroke_width_values": unsupported,
        "note": (
            "Declared values only; CSS inheritance, transforms, vector-effect, "
            "and external stylesheets can change effective rendered widths."
        ),
    }


def render_svg(path: Path, viewbox: tuple[float, float, float, float],
               scale: int, max_dimension: int) -> Image.Image:
    _, _, vbw, vbh = viewbox
    factor = min(float(scale), max_dimension / max(vbw, vbh))
    out_w = max(1, round(vbw * factor))
    out_h = max(1, round(vbh * factor))
    png = cairosvg.svg2png(
        url=str(path),
        output_width=out_w,
        output_height=out_h,
    )
    from io import BytesIO
    return Image.open(BytesIO(png)).convert("RGBA")


def evaluate(path: Path, scale: int = 48,
             max_dimension: int = 2048) -> dict[str, Any]:
    tree = ET.parse(path)
    root = tree.getroot()
    if local_name(root.tag) != "svg":
        raise ValueError("Root XML element is not <svg>.")

    vx, vy, vbw, vbh = get_viewbox(root)
    image = render_svg(path, (vx, vy, vbw, vbh), scale, max_dimension)
    alpha = image.getchannel("A")
    width_px, height_px = image.size

    # Rendered visible-pixel bounding box. Alpha threshold avoids counting
    # extremely faint antialiasing noise as substantial geometry.
    mask = alpha.point(lambda a: 255 if a > INK_THRESHOLD else 0)
    bbox = mask.getbbox()

    total_pixels = width_px * height_px
    alpha_sum = sum(alpha.getdata()) / 255.0
    ink_area_user = alpha_sum / ((width_px / vbw) * (height_px / vbh))
    canvas_area_user = vbw * vbh
    coverage = alpha_sum / total_pixels if total_pixels else 0.0

    if bbox:
        left, top, right, bottom = bbox
        bbox_w_px = right - left
        bbox_h_px = bottom - top
        sx = vbw / width_px
        sy = vbh / height_px
        bbox_x = vx + left * sx
        bbox_y = vy + top * sy
        bbox_w = bbox_w_px * sx
        bbox_h = bbox_h_px * sy
        bbox_area = bbox_w * bbox_h
        bbox_occupancy = (
            ink_area_user / bbox_area if bbox_area > 0 else 0.0
        )
        occupancy_x = bbox_w / vbw
        occupancy_y = bbox_h / vbh

        # Alpha-weighted centroid in SVG user coordinates.
        weighted_x = weighted_y = weight_sum = 0.0
        for index, raw_alpha in enumerate(alpha.getdata()):
            if raw_alpha:
                a = raw_alpha / 255.0
                px = index % width_px
                py = index // width_px
                weight_sum += a
                weighted_x += a * (vx + (px + 0.5) * sx)
                weighted_y += a * (vy + (py + 0.5) * sy)

        centroid_x = weighted_x / weight_sum if weight_sum else None
        centroid_y = weighted_y / weight_sum if weight_sum else None
        grid_center_x = vx + vbw / 2
        grid_center_y = vy + vbh / 2
        centroid_offset = (
            math.hypot(centroid_x - grid_center_x,
                       centroid_y - grid_center_y)
            if centroid_x is not None else None
        )
        bbox_center_x = bbox_x + bbox_w / 2
        bbox_center_y = bbox_y + bbox_h / 2
    else:
        bbox_x = bbox_y = bbox_w = bbox_h = 0.0
        bbox_area = bbox_occupancy = occupancy_x = occupancy_y = 0.0
        centroid_x = centroid_y = centroid_offset = None
        bbox_center_x = bbox_center_y = None

    # Negative space is reported in two useful ways:
    # 1. whole-canvas unpainted fraction;
    # 2. unpainted fraction inside the visible bounding box.
    canvas_negative_space = max(0.0, 1.0 - coverage)
    bbox_negative_space = (
        max(0.0, 1.0 - bbox_occupancy) if bbox else None
    )

    stroke = collect_stroke_metadata(root, min(vbw, vbh))

    return {
        "file": str(path),
        "viewBox": [vx, vy, vbw, vbh],
        "render": {
            "pixels": [width_px, height_px],
            "alpha_threshold": INK_THRESHOLD,
        },
        "bounding_box": {
            "x": bbox_x,
            "y": bbox_y,
            "width": bbox_w,
            "height": bbox_h,
            "center": [bbox_center_x, bbox_center_y],
            "aspect_ratio": (bbox_w / bbox_h) if bbox_h else None,
        },
        "occupancy": {
            "horizontal": occupancy_x,
            "vertical": occupancy_y,
            "ink_coverage_of_canvas": coverage,
            "ink_coverage_of_bounding_box": bbox_occupancy,
        },
        "area": {
            "ink_area_svg_units_squared": ink_area_user,
            "canvas_area_svg_units_squared": canvas_area_user,
            "bounding_box_area_svg_units_squared": bbox_area,
        },
        "centroid": {
            "x": centroid_x,
            "y": centroid_y,
            "grid_center": [vx + vbw / 2, vy + vbh / 2],
            "distance_from_grid_center": centroid_offset,
            "normalized_distance_from_grid_center": (
                centroid_offset / math.hypot(vbw, vbh)
                if centroid_offset is not None else None
            ),
        },
        "negative_space": {
            "whole_canvas_ratio": canvas_negative_space,
            "inside_bounding_box_ratio": bbox_negative_space,
            "note": (
                "These are unpainted-area ratios, not a topological count of "
                "enclosed holes. Transparent gaps and exterior margins are "
                "included."
            ),
        },
        "stroke": stroke,
    }


def print_report(report: dict[str, Any]) -> None:
    bb = report["bounding_box"]
    occ = report["occupancy"]
    area = report["area"]
    cen = report["centroid"]
    neg = report["negative_space"]
    stroke = report["stroke"]

    def pct(v: float | None) -> str:
        return "n/a" if v is None else f"{v * 100:.2f}%"

    print(f"\nSVG evaluation: {report['file']}")
    print(f"viewBox: {report['viewBox']}")
    print("\nGEOMETRY")
    print(
        f"  Bounding box: x={bb['x']:.3f}, y={bb['y']:.3f}, "
        f"w={bb['width']:.3f}, h={bb['height']:.3f}"
    )
    print(f"  Aspect ratio: {bb['aspect_ratio']}")
    print("\nOCCUPANCY")
    print(f"  Horizontal: {pct(occ['horizontal'])}")
    print(f"  Vertical:   {pct(occ['vertical'])}")
    print(f"  Canvas ink: {pct(occ['ink_coverage_of_canvas'])}")
    print(f"  BBox ink:   {pct(occ['ink_coverage_of_bounding_box'])}")
    print("\nAREA")
    print(f"  Ink: {area['ink_area_svg_units_squared']:.3f} SVG units²")
    print("\nCENTROID")
    print(f"  Position: ({cen['x']}, {cen['y']})")
    print(f"  Distance from grid center: {cen['distance_from_grid_center']}")
    print("\nNEGATIVE SPACE")
    print(f"  Whole canvas: {pct(neg['whole_canvas_ratio'])}")
    print(f"  Inside bbox:  {pct(neg['inside_bounding_box_ratio'])}")
    print("\nSTROKE (declared SVG values)")
    print(f"  Widths: {stroke['declared_stroke_widths']}")
    print(f"  Mean: {stroke['stroke_width_mean']}")
    print(f"  CV: {stroke['stroke_width_cv']}")
    print(f"  Mean/grid: {stroke['stroke_width_mean_over_grid']}")
    print()


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Measure visual geometry and rendered occupancy of SVG icons."
    )
    parser.add_argument("input", type=Path, help="SVG file or directory")
    parser.add_argument("--scale", type=int, default=48,
                        help="Render pixels per SVG user unit (default: 48)")
    parser.add_argument("--max-dimension", type=int, default=2048,
                        help="Maximum render dimension in pixels (default: 2048)")
    parser.add_argument("--json", type=Path, metavar="PATH",
                        help="Write JSON report; for directory input, PATH is a directory")
    args = parser.parse_args()

    if args.scale < 1 or args.max_dimension < 32:
        parser.error("--scale must be positive and --max-dimension at least 32")

    files = [args.input] if args.input.is_file() else sorted(args.input.rglob("*.svg"))
    if not files:
        parser.error(f"No SVG files found: {args.input}")

    reports = []
    failed = False
    for file in files:
        try:
            report = evaluate(file, args.scale, args.max_dimension)
            reports.append(report)
            print_report(report)
        except Exception as exc:
            failed = True
            print(f"ERROR {file}: {exc}", file=sys.stderr)

    if args.json:
        if args.input.is_dir():
            args.json.mkdir(parents=True, exist_ok=True)
            for report in reports:
                source = Path(report["file"])
                output = args.json / f"{source.stem}.metrics.json"
                output.write_text(json.dumps(report, indent=2), encoding="utf-8")
        else:
            args.json.parent.mkdir(parents=True, exist_ok=True)
            args.json.write_text(
                json.dumps(reports[0] if len(reports) == 1 else reports,
                           indent=2),
                encoding="utf-8",
            )

    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
