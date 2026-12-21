#!/usr/bin/env python3
"""Generate sample reports, a minimal xlsx workbook, and macOS app icons."""

from __future__ import annotations

import csv
import json
import math
import os
import struct
import zipfile
import zlib
from datetime import date, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SAMPLE = ROOT / "SampleData"
ICON_DIR = ROOT / "QuantMac" / "Assets.xcassets" / "AppIcon.appiconset"


def daterange(start: date, days: int) -> list[date]:
    out = []
    d = start
    while len(out) < days:
        if d.weekday() < 5:
            out.append(d)
        d += timedelta(days=1)
    return out


def build_equity() -> list[dict]:
    days = daterange(date(2024, 1, 2), 180)
    equity = 1_000_000.0
    rows = []
    for i, d in enumerate(days):
        shock = math.sin(i / 9.0) * 0.006 + math.cos(i / 17.0) * 0.003
        drift = 0.00055
        equity *= 1 + drift + shock
        rows.append({"date": d.isoformat(), "equity": round(equity, 2), "symbol": "STRATEGY"})
    return rows


def build_trades(equity_rows: list[dict]) -> list[dict]:
    symbols = ["AAPL", "MSFT", "NVDA", "SPY"]
    trades = []
    px = {"AAPL": 185.0, "MSFT": 375.0, "NVDA": 48.0, "SPY": 470.0}
    for i, row in enumerate(equity_rows[::6]):
        symbol = symbols[i % len(symbols)]
        side = "BUY" if i % 3 != 2 else "SELL"
        qty = 20 + (i % 5) * 5
        px[symbol] *= 1 + math.sin(i / 4.0) * 0.01
        pnl = round((8.5 if i % 4 != 3 else -6.2) * (1 + (i % 3) * 0.3) * 10, 2)
        trades.append(
            {
                "date": row["date"],
                "symbol": symbol,
                "side": side,
                "quantity": qty if side == "BUY" else -qty,
                "price": round(px[symbol], 2),
                "pnl": pnl,
                "fee": 1.25,
            }
        )
    return trades


def build_positions() -> list[dict]:
    return [
        {"symbol": "AAPL", "quantity": 120, "avgCost": 178.4, "marketValue": 22860.0, "price": 190.5},
        {"symbol": "MSFT", "quantity": 80, "avgCost": 360.0, "marketValue": 31200.0, "price": 390.0},
        {"symbol": "NVDA", "quantity": 150, "avgCost": 45.2, "marketValue": 13200.0, "price": 88.0},
        {"symbol": "SPY", "quantity": 40, "avgCost": 468.0, "marketValue": 20120.0, "price": 503.0},
        {"symbol": "BTC", "quantity": 0.35, "avgCost": 42000.0, "marketValue": 22750.0, "price": 65000.0},
    ]


def write_csv(path: Path, rows: list[dict], fieldnames: list[str]) -> None:
    with path.open("w", newline="", encoding="utf-8") as fh:
        writer = csv.DictWriter(fh, fieldnames=fieldnames, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def col_letter(idx: int) -> str:
    n = idx + 1
    letters = ""
    while n:
        n, rem = divmod(n - 1, 26)
        letters = chr(65 + rem) + letters
    return letters


def write_xlsx(path: Path, sheets: dict[str, list[dict]]) -> None:
    shared: list[str] = []
    shared_index: dict[str, int] = {}

    def sid(value: str) -> int:
        if value not in shared_index:
            shared_index[value] = len(shared)
            shared.append(value)
        return shared_index[value]

    sheet_xml = []
    workbook_sheets = []
    rels = []
    for i, (name, rows) in enumerate(sheets.items(), start=1):
        headers = list(rows[0].keys()) if rows else []
        lines = [
            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
            '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>',
        ]
        all_rows = [dict(zip(headers, headers))] + rows if headers else []
        # header row uses strings
        if headers:
            cells = []
            for c, header in enumerate(headers):
                ref = f"{col_letter(c)}1"
                cells.append(f'<c r="{ref}" t="s"><v>{sid(str(header))}</v></c>')
            lines.append(f'<row r="1">{"".join(cells)}</row>')
            for r_idx, row in enumerate(rows, start=2):
                cells = []
                for c, header in enumerate(headers):
                    ref = f"{col_letter(c)}{r_idx}"
                    value = row[header]
                    if isinstance(value, (int, float)) and not isinstance(value, bool):
                        cells.append(f'<c r="{ref}"><v>{value}</v></c>')
                    else:
                        cells.append(f'<c r="{ref}" t="s"><v>{sid(str(value))}</v></c>')
                lines.append(f'<row r="{r_idx}">{"".join(cells)}</row>')
        lines.append("</sheetData></worksheet>")
        sheet_xml.append((i, name, "\n".join(lines)))
        workbook_sheets.append(f'<sheet name="{name}" sheetId="{i}" r:id="rId{i}"/>')
        rels.append(
            f'<Relationship Id="rId{i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet{i}.xml"/>'
        )

    sst = [
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
        f'<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="{len(shared)}" uniqueCount="{len(shared)}">',
    ]
    for text in shared:
        escaped = (
            text.replace("&", "&amp;")
            .replace("<", "&lt;")
            .replace(">", "&gt;")
        )
        sst.append(f"<si><t>{escaped}</t></si>")
    sst.append("</sst>")

    workbook = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        f'<sheets>{"".join(workbook_sheets)}</sheets></workbook>'
    )
    workbook_rels = (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        + "".join(rels)
        + '<Relationship Id="rIdSST" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>'
        + "</Relationships>"
    )
    root_rels = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>
"""
    content_types = [
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">',
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>',
        '<Default Extension="xml" ContentType="application/xml"/>',
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>',
        '<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>',
    ]
    for i, _, _ in sheet_xml:
        content_types.append(
            f'<Override PartName="/xl/worksheets/sheet{i}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        )
    content_types.append("</Types>")

    with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
        zf.writestr("[Content_Types].xml", "\n".join(content_types))
        zf.writestr("_rels/.rels", root_rels)
        zf.writestr("xl/workbook.xml", workbook)
        zf.writestr("xl/_rels/workbook.xml.rels", workbook_rels)
        zf.writestr("xl/sharedStrings.xml", "\n".join(sst))
        for i, _, xml in sheet_xml:
            zf.writestr(f"xl/worksheets/sheet{i}.xml", xml)


def png_rgba(width: int, height: int, pixels: bytes) -> bytes:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    raw = b"".join(b"\x00" + pixels[y * width * 4 : (y + 1) * width * 4] for y in range(height))
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")


def render_icon(size: int) -> bytes:
    pixels = bytearray(size * size * 4)
    cx = cy = (size - 1) / 2
    radius = size * 0.46
    for y in range(size):
        for x in range(size):
            dx = x - cx
            dy = y - cy
            dist = math.hypot(dx, dy)
            i = (y * size + x) * 4
            if dist > radius:
                pixels[i : i + 4] = b"\x00\x00\x00\x00"
                continue
            t = y / max(size - 1, 1)
            r = int(14 + 10 * t)
            g = int(22 + 18 * t)
            b = int(28 + 16 * t)
            # rising polyline
            nx = x / max(size - 1, 1)
            curve = 0.62 - 0.28 * math.sin(nx * math.pi * 1.15) - 0.12 * nx
            py = curve * size
            if abs(y - py) < max(1.4, size * 0.018) and 0.16 * size < x < 0.84 * size:
                r, g, b = 79, 199, 158
            pixels[i] = r
            pixels[i + 1] = g
            pixels[i + 2] = b
            pixels[i + 3] = 255
    return png_rgba(size, size, bytes(pixels))


def write_icons() -> None:
    ICON_DIR.mkdir(parents=True, exist_ok=True)
    sizes = {
        "icon_16.png": 16,
        "icon_32.png": 32,
        "icon_64.png": 64,
        "icon_128.png": 128,
        "icon_256.png": 256,
        "icon_512.png": 512,
        "icon_1024.png": 1024,
    }
    cache: dict[int, bytes] = {}
    for name, size in sizes.items():
        cache.setdefault(size, render_icon(size))
        (ICON_DIR / name).write_bytes(cache[size])


def main() -> None:
    SAMPLE.mkdir(parents=True, exist_ok=True)
    equity = build_equity()
    trades = build_trades(equity)
    positions = build_positions()
    write_csv(SAMPLE / "equity_curve.csv", equity, ["date", "equity", "symbol"])
    write_csv(SAMPLE / "trades.csv", trades, ["date", "symbol", "side", "quantity", "price", "pnl", "fee"])
    write_csv(SAMPLE / "positions.csv", positions, ["symbol", "quantity", "avgCost", "marketValue", "price"])
    report = {
        "name": "Demo Multi-Asset Strategy",
        "equity": equity,
        "trades": trades,
        "positions": positions,
    }
    (SAMPLE / "strategy_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    write_xlsx(
        SAMPLE / "trades.xlsx",
        {
            "equity": equity,
            "trades": trades,
            "positions": positions,
        },
    )
    write_icons()
    print(f"Wrote sample data to {SAMPLE}")
    print(f"Wrote icons to {ICON_DIR}")


if __name__ == "__main__":
    main()
